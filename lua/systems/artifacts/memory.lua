-- This is the memory analysis engine module that is responsible for
-- 1. Exact address-range calculations
-- 2. Establishing relationships between ELF metadata
-- 3. Constructing linked inspection reports
-- 4. Loading and caching structured indexes asynchronously

-- Static ELF relationships

local M = {}

local A = require("systems.artifacts.analysis")
local index = require("systems.artifacts.index")
local artifact = require("systems.artifacts.artifact")
local uv = vim.uv

local function linked(item)
	return item.elf_type == 2
	    or item.elf_type == 3
end

-- return the displacement within a half-open interval
-- avoid overflowing iniside the exclusive endpoint
function M.inside(value, base, size)
	local delta = A.subtract(value, base)

	if delta and A.compare(delta, size) == -1 then
		return delta
	end
end

local function fits(base, size, outer, capacity)
	local delta = A.subtract(base, outer)

	local remaining = delta and A.subtract(capacity, delta)

	return remaining ~= nil
	    and A.compare(size, remaining) <= 0
end

local function allocated(s)
	return s.flags:find("A", 1, true) ~= nil
end

local function tls(s)
	return s.flags:find("T", 1, true) ~= nil
end

-- determine whether an ordinary allocated section belongs to a LOAD segment
-- TLS has separate template semantics
function M.contains_segment(p, s)
	if p.type ~= "LOAD" or not allocated(s)
	    or tls(s) or A.compare(s.size, "0") == 0 then
		return false
	end

	if not fits(s.address, s.size, p.address, p.memsz) then
		return false
	end

	if s.type == "NOBITS" then
		return true
	end

	-- file-backed sections must agree in both address spaces.
	return fits(s.offset, s.size, p.offset, p.filesz)
	    and A.compare(
		    A.subtract(s.address, p.address), A.subtract(s.offset, p.offset)
	    ) == 0
end

-- Translate a linked virtual address to an ELF file offset
function M.va_to_file(p, address)
	if p.type ~= "LOAD" then
		return nil
	end

	local delta = M.inside(address, p.address, p.memsz)

	if not delta then
		return nil
	end

	if A.compare(delta, p.filesz) >= 0 then
		return nil, "zero-fill"
	end

	return A.add(p.offset, delta), "file-backed"
end

-- Translate an ELF file offset to a linked virtual address
function M.file_to_va(p, offset)
	if p.type ~= "LOAD" then
		return nil
	end

	local delta = M.inside(offset, p.offset, p.filesz)

	if delta then
		return A.add(p.address, delta)
	end
end

local function span(base, size)
	local stop = A.add(base, size)

	if not stop then
		local last = A.subtract(size, "1")

		stop = last
		    and A.compare(
			    A.add(base, last), "ffffffffffffffff"
		    ) == 0 and "2^64" or "overflow"
	end

	return "[" .. base .. ", " .. stop .. ")"
end

local function find(rows, number)
	for _, row in ipairs(rows) do
		if row.number == number then
			return row
		end
	end
end

-- Reject invalid LOAD relationships before using them
local function validate(item, segments)
	local file_size = A.size_hex(
		("%.0f"):format(item.size)
	)

	for _, p in ipairs(segments) do
		if p.type == "LOAD" then
			local last = A.subtract(p.memsz, "1")

			if (
				    A.compare(p.filesz, "0") > 0
				    and not fits(
					    p.offset, p.filesz, "0", file_size
				    )
			    )
			    or A.compare(p.filesz, p.memsz) > 0
			    or (last and not A.add(p.address, last)) then
				return nil, "Invalid PT_LOAD #" .. p.number
			end
		end
	end

	return true
end

-- Read an explicitly bounded byte range directly from disk
local function hex_dump(item, value)
	local start, stop =
	    value:match("^(%S+) (%S+)$")

	local length = A.subtract(stop, start)

	local file_size = A.size_hex(
		("%.0f"):format(item.size)
	)

	if not length
	    or A.compare(length, "100") > 0
	    or A.compare(stop, file_size) > 0
	    or A.compare(stop, "1fffffffffffff") > 0 then
		return nil,
		    "Choose a file-backed range of at most 0x100 bytes"
	end

	local fd, err = uv.fs_open(item.path, "r", 0)

	if not fd then
		return nil, err
	end

	local bytes, read_err = uv.fs_read(
		fd,
		tonumber(length:sub(3), 16),
		tonumber(start:sub(3), 16)
	)

	uv.fs_close(fd)

	if not bytes
	    or #bytes ~= tonumber(length:sub(3), 16) then
		return nil, read_err or "Short file read"
	end

	local lines = {
		"File offsets (unrelocated bytes):",
	}

	for i = 1, #bytes, 16 do
		local chunk = bytes:sub(i, i + 15)

		local hex = chunk:gsub(".", function(c)
			return ("%02x "):format(c:byte())
		end)

		lines[#lines + 1] =
		    ("%s  %-48s |%s|"):format(
			    A.add(start, ("%x"):format(i - 1)),
			    hex,
			    (chunk:gsub("[^ -~]", "."))
		    )
	end

	return {
		lines = lines,
		links = {},
	}
end

-- Find a preceding symbol within the containing section.
-- A zero-size symbol does not establish containment.
local function nearest(symbols, section, address)
	local best, best_delta, best_contains

	for _, sym in ipairs(symbols) do
		if sym.section == section.number
		    and sym.type ~= "TLS"
		    and sym.type ~= "FILE"
		    and sym.type ~= "SECTION"
		    and not sym.name:match("^%$[axdt]$")
		    and not sym.name:match("^%$[axdt]%.")
		    and M.inside(
			    sym.address,
			    section.address,
			    section.size
		    ) then
			local delta = A.subtract(
				address,
				sym.address
			)

			local size = A.size_hex(sym.size)

			local contains =
			    delta and size
			    and A.compare(delta, size) < 0

			if delta and (
				    not best_delta
				    or A.compare(delta, best_delta) < 0
				    or (
					    A.compare(delta, best_delta) == 0
					    and contains
					    and not best_contains
				    )
			    ) then
				best = sym
				best_delta = delta
				best_contains = contains
			end
		end
	end

	return best, best_delta
end

-- Construct display lines and structured links together.
function M.describe(item, id, value, data)
	if id == "mem_bytes" then
		return hex_dump(item, value)
	end

	local sections = data.sections or {}
	local segments = data.segments or {}
	local symbols = data.symbols or {}

	local ok, err = validate(item, segments)

	if not ok then
		return nil, err
	end

	local lines, links = {}, {}

	local function line(text)
		lines[#lines + 1] = text
	end

	local function link(text, target, input)
		line(text)

		links[#lines] = {
			id = target,
			input = input,
			label = text,
		}
	end

	local function section_link(s)
		link(
			("Section [%s] %s (%s)"):format(
				s.number,
				s.name,
				s.type
			),
			"mem_section",
			s.number
		)
	end

	local function segment_link(p)
		link(
			("Segment [%s] %s %s"):format(
				p.number,
				p.type,
				p.flags
			),
			"mem_segment",
			p.number
		)
	end

	local function bytes_link(off, available)
		local count =
		    A.compare(available, "40") < 0
		    and available
		    or "0x40"

		local stop = A.add(off, count)

		if stop and A.range(off .. " " .. stop) then
			link(
				"Inspect file bytes: " .. span(off, count),
				"mem_bytes",
				off .. " " .. stop
			)
		end
	end

	line(
		"Static ELF analysis; no runtime load bias or relocation applied."
	)

	-- LOADABLE MEMORY OVERVIEW

	if id == "mem_summary" then
		if not linked(item) then
			return nil,
			    "Loadable memory requires ET_EXEC or ET_DYN"
		end

		local file, mem, zero =
		    "0x0", "0x0", "0x0"

		for _, p in ipairs(segments) do
			if p.type == "LOAD" then
				segment_link(p)

				line(
					"  VA " .. span(p.address, p.memsz)
					.. " file=" .. p.filesz
					.. " mem=" .. p.memsz
				)

				file = A.add(file, p.filesz)
				mem = A.add(mem, p.memsz)

				zero = A.add(
					zero,
					A.subtract(p.memsz, p.filesz)
				)
			end
		end

		line(
			"Sum of PT_LOAD file sizes: "
			.. (file or "overflow")
		)

		line(
			"Sum of PT_LOAD memory sizes: "
			.. (mem or "overflow")
		)

		line(
			"Sum of zero-fill tails: "
			.. (zero or "overflow")
		)

		line(
			"Sums are not unique bytes, page-rounded RSS, or file size."
		)

		-- SECTION DETAILS OR SECTION SYMBOLS
	elseif id == "mem_section"
	    or id == "mem_symbols" then
		local s = find(sections, value)

		if not s then
			return nil,
			    "Unknown section index: " .. value
		end

		line(
			("Section [%s] %s (%s)"):format(
				s.number,
				s.name,
				s.type
			)
		)

		if id == "mem_symbols" then
			local count = 0

			for _, sym in ipairs(symbols) do
				if sym.section == s.number then
					count = count + 1

					if count <= 2000 then
						local label = index.label(
							"symbols",
							sym
						)

						if linked(item)
						    and allocated(s)
						    and not tls(s)
						    and sym.type ~= "TLS"
						    and sym.type ~= "FILE"
						    and sym.type ~= "SECTION"
						    and M.inside(
							    sym.address,
							    s.address,
							    s.size
						    ) then
							link(
								label,
								"mem_address",
								sym.address
							)
						else
							line(label)
						end
					end
				end
			end

			line(
				(
					"Matching symbols: %d (showing at most 2000; gL searches all)"
				):format(count)
			)
		else
			line(
				"Flags: " .. s.flags
				.. " | alignment: " .. s.alignment
				.. " | entry size: " .. s.entry_size
			)

			line(
				"Size: " .. s.size
				.. " | sh_link: " .. s.link
				.. " | sh_info: " .. s.info
			)

			if linked(item)
			    and allocated(s)
			    and not tls(s) then
				line(
					"Linked VA range: "
					.. span(s.address, s.size)
				)

				for _, p in ipairs(segments) do
					if M.contains_segment(p, s) then
						segment_link(p)
					end
				end

				if A.compare(s.size, "0") > 0 then
					link(
						"Inspect linked address: " .. s.address,
						"mem_address",
						s.address
					)
				end
			else
				line(
					"sh_addr: " .. s.address
					.. " (not an ordinary linked VA range)"
				)
			end

			line("sh_offset: " .. s.offset)

			if s.type == "NOBITS" then
				line("NOBITS: no stored section contents.")
			else
				line(
					"File range: "
					.. span(s.offset, s.size)
				)

				bytes_link(s.offset, s.size)
			end

			link(
				"List symbols in section",
				"mem_symbols",
				s.number
			)

			line("gL: search all symbols in this section")

			if s.flags:find("X", 1, true)
			    and not s.duplicate_name
			    and s.type ~= "NOBITS" then
				link(
					"Disassemble section: " .. s.name,
					"disasm_section",
					s.name
				)
			end
		end

		-- SEGMENT DETAILS
	elseif id == "mem_segment" then
		local p = find(segments, value)

		if not p then
			return nil,
			    "Unknown program header index: " .. value
		end

		line(
			("Segment [%s] %s %s"):format(
				p.number,
				p.type,
				p.flags
			)
		)

		line(
			"p_vaddr: " .. p.address
			.. " | p_paddr: " .. p.physical
			.. " (header value only)"
		)

		line(
			"p_offset: " .. p.offset
			.. " | p_align: " .. p.alignment
		)

		line(
			"p_filesz: " .. p.filesz
			.. " | p_memsz: " .. p.memsz
		)

		if p.type == "LOAD" then
			line(
				"Linked VA range: "
				.. span(p.address, p.memsz)
			)

			line(
				"File range: "
				.. span(p.offset, p.filesz)
			)

			line(
				"Zero-fill tail: "
				.. A.subtract(p.memsz, p.filesz)
			)

			bytes_link(p.offset, p.filesz)

			if A.compare(p.memsz, "0") > 0 then
				link(
					"Inspect linked address: " .. p.address,
					"mem_address",
					p.address
				)
			end

			for _, s in ipairs(sections) do
				if M.contains_segment(p, s) then
					section_link(s)
				end
			end
		else
			line(
				"Not PT_LOAD; not used for ordinary VA/file translation."
			)
		end

		-- ADDRESS AND FILE OFFSET LOOKUP
	elseif id == "mem_address"
	    or id == "mem_offset" then
		local is_va = id == "mem_address"

		if is_va and not linked(item) then
			return nil,
			    "Address translation requires ET_EXEC or ET_DYN"
		end

		if not is_va and A.compare(
			    value,
			    A.size_hex(("%.0f"):format(item.size))
		    ) >= 0 then
			return nil, "Offset outside artifact"
		end

		line(
			(is_va and "Linked VA: " or "File offset: ")
			.. value
		)

		local mapped = false

		for _, p in ipairs(segments) do
			local translated, status

			if is_va then
				translated, status =
				    M.va_to_file(p, value)
			else
				translated =
				    M.file_to_va(p, value)
			end

			if translated or status then
				mapped = true

				segment_link(p)

				if translated then
					if is_va then
						link(
							"Mapped file offset: " .. translated,
							"mem_offset",
							translated
						)

						bytes_link(
							translated,
							A.subtract(
								p.filesz,
								A.subtract(value, p.address)
							)
						)
					else
						link(
							"Mapped linked VA: " .. translated,
							"mem_address",
							translated
						)

						bytes_link(
							value,
							A.subtract(
								p.filesz,
								A.subtract(value, p.offset)
							)
						)
					end
				else
					line(
						"Zero-fill tail: no corresponding file bytes."
					)
				end
			end
		end

		if not mapped then
			line("No PT_LOAD mapping.")
		end

		for _, s in ipairs(sections) do
			local hit

			if is_va then
				hit =
				    allocated(s)
				    and not tls(s)
				    and M.inside(
					    value,
					    s.address,
					    s.size
				    )
			else
				hit =
				    s.type ~= "NOBITS"
				    and M.inside(
					    value,
					    s.offset,
					    s.size
				    )
			end

			if hit then
				section_link(s)

				if is_va then
					local sym, delta = nearest(
						symbols,
						s,
						value
					)

					if sym then
						local size = A.size_hex(sym.size)

						local within =
						    size
						    and A.compare(delta, size) < 0

						line(
							(
								"Nearest symbol: %s + %s (%s)"
							):format(
								sym.name,
								delta,
								within
								and "within symbol size"
								or "containment not established"
							)
						)
					end

					if s.flags:find("X", 1, true)
					    and s.type ~= "NOBITS" then
						local remaining =
						    A.subtract(s.size, hit)

						local stop = A.add(
							value,
							A.compare(remaining, "40") < 0
							and remaining
							or "40"
						)

						if stop and A.range(
							    value .. " " .. stop
						    ) then
							link(
								"Disassemble address window",
								"disasm_range",
								value .. " " .. stop
							)
						end

						link(
							"Address to source: " .. value,
							"addr2line",
							value
						)
					end
				else
					bytes_link(
						value,
						A.subtract(s.size, hit)
					)
				end
			end
		end
	else
		return nil, "Unknown memory action"
	end

	return {
		lines = lines,
		links = links,
	}
end

-- Load the necessary indexes asynchronously.
-- Cache complete indexes per session, artifact and reader.
function M.run(item, reader, id, value, cache, callback)
	local cancelled, stop = false, nil

	local data = {}

	local kinds =
	    id == "mem_bytes"
	    and {}
	    or { "sections" }

	if id ~= "mem_bytes"
	    and linked(item)
	    and id ~= "mem_symbols" then
		kinds[#kinds + 1] = "segments"
	end

	if id == "mem_symbols"
	    or id == "mem_address" then
		kinds[#kinds + 1] = "symbols"
	end

	local function next_kind()
		if cancelled then
			return
		end

		local kind = table.remove(kinds, 1)

		if not kind then
			if not artifact.same(
				    item,
				    artifact.identify(item.path)
			    ) then
				callback(
					nil,
					"Artifact changed during memory inspection"
				)

				return
			end

			local ok, result, err = pcall(
				M.describe,
				item,
				id,
				value,
				data
			)

			if not ok then
				callback(nil, tostring(result))
				return
			end

			if not artifact.same(
				    item,
				    artifact.identify(item.path)
			    ) then
				callback(
					nil,
					"Artifact changed during memory inspection"
				)
			else
				callback(result, err)
			end

			return
		end

		local saved = cache[kind]

		if saved
		    and saved.reader == reader
		    and artifact.same(saved.item, item) then
			data[kind] = saved.rows

			vim.schedule(next_kind)

			return
		end

		stop = index.load(
			item,
			kind,
			reader,

			function(rows, err)
				if cancelled then
					return
				end

				stop = nil

				if not rows then
					callback(nil, err)
					return
				end

				cache[kind] = {
					item = item,
					reader = reader,
					rows = rows,
				}

				data[kind] = rows

				vim.schedule(next_kind)
			end
		)
	end

	vim.schedule(next_kind)

	return function()
		cancelled = true

		if stop then
			stop()
		end
	end
end

return M

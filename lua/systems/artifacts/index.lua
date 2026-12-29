-- This module is responsible for the structured discovery, it uses the existing
-- asynchronous runner, but with a separate, larger output budget than the persistent 
-- report output buffer that truncated at a set size.

local M = {}

local analysis = require("systems.artifacts.analysis")
local artifact = require("systems.artifacts.artifact")
local runner = require("systems.artifacts.runner")

local function parser(kind)
	local table_name = "unknown"
	local segment_number = 0
	local in_segments = false

	return function(line)
		if kind == "symbols" then
			local heading = line:match("^Symbol table '(.-)'")

			if heading then
				table_name = heading
			end

			if not line:match("^%s*%d+:") then
				return
			end

			local num, address, size, typ, bind, vis, ndx, name =
				line:match(
					"^%s*(%d+):%s+(%x+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s*(.-)%s*$"
				)

			address = analysis.address(address)

			if not address then
				return nil, "Unrecognized symbol row: " .. line
			end

			-- ignore unnamed entries
			if name == "" then
				return
			end

			local row = {
				number = num,
				name = name,
				address = address,
				size = size,
				type = typ,
				binding = bind,
				visibility = vis,
				section = ndx,
				table_name = table_name,
				raw = line,
			}

			row.search = table.concat({
				name, address, typ, bind,
				vis, ndx, table_name,
			}, " "):lower()

			return row
		end

		-- program-header parsing
		if kind == "segments" then
			if line:match("^Program Headers:") then
				in_segments = true

			elseif line:match("^%s*Section to Segment mapping:") then
				in_segments = false
			end

			if not in_segments
				or not line:match("^%s*%S+%s+0x") then

				return
			end

			local typ, off, va, pa, filesz,
				memsz, flags, align =
				line:match(
					"^%s*(%S+)%s+(0x%x+)%s+(0x%x+)%s+(0x%x+)%s+(0x%x+)%s+(0x%x+)%s*(.-)%s+(0x%x+)%s*$"
				)

			if not align then
				return nil, "Unrecognized program header: " .. line
			end

			local row = {
				number = tostring(segment_number),
				type = typ,
				offset = off,
				address = va,
				physical = pa,
				filesz = filesz,
				memsz = memsz,
				flags = flags:gsub("%s", ""),
				alignment = align,
			}

			segment_number = segment_number + 1

			return row
		end

		-- section table parsing
		if not line:match("^%s*%[%s*%d+%]") then
			return
		end

		local num, name, typ, address, offset,
			size, es, flags, link, info, align =
			line:match(
				"^%s*%[%s*(%d+)%]%s*(.-)%s+(%S+)%s+(%x+)%s+(%x+)%s+(%x+)%s+(%x+)%s*(%S*)%s+(%d+)%s+(%d+)%s+(%d+)%s*$"
			)

		address = analysis.address(address)

		if not address then
			return nil, "Unrecognized section row: " .. line
		end

		-- section zero is reserved null section
		if num == "0" then
			return
		end

		local row = {
			number = num,
			name = name,
			type = typ,
			address = address,
			offset = "0x" .. offset,
			size = "0x" .. size,
			flags = flags,
			entry_size = "0x" .. es,
			link = link,
			info = info,
			alignment = align,
		}

		row.search = table.concat({
			name, typ, address, row.offset,
			row.size, flags, num
		}, " "):lower()

		return row
	end
end

-- display an indexed entry without losing its structured fields
function M.label(kind, row)
	if kind == "symbols" then
		return (
			"%s | %s %s  %s  size=%s  %s:%s [%s]"
		):format(
			row.name, row.type, row.binding, row.address,
			row.size, row.table_name, row.number, row.section
		)
	end

	return (
		"%s  |  [%s] %s %s  VA=%s off=%s size=%s"
	):format(
		row.name, row.number, row.type, row.flags,
		row.address, row.offset, row.size
	)
end

-- reuse our existing exact-width address analysis
function M.context(item, row)
	-- only linked executables and shared object support this current connected virtual-addr analysis.
	if item.elf_type ~= 2 and item.elf_type ~= 3 then
		return
	end

	local ctx = analysis.selection({
		id = "symbols",
	}, row.raw)

	if not ctx then
		return
	end

	-- not to pass incomplete symbol name to objdump
	if ctx.symbol ~= row.name then
		ctx.symbol = nil
	end

	ctx.item = item
	ctx.from = "symbol_index"

	return ctx
end

function M.section_choices(row)
	local choices = {
		{
			id = "mem_section",
			input = row.number,
			label = "Section details: " .. row.name,
		},
		{
			id = "mem_symbols",
			input = row.number,
			label = "Symbols in section: " .. row.name,
		},
	}

	-- NOBITS sections such as .bss have no stored section bytes
	if row.type ~= "NOBITS" and row.type ~= "NULL" then
		choices[#choices + 1] = {
			id = "hex_section",
			input = row.number,
			label = "Hex dump section: " .. row.name,
		}
	end

	-- avoid ambiguous name-based disassembly when sections have duplicate names
	if row.flags:find("X", 1, true)
		and row.name ~= ""
		and not row.duplicate_name then

		choices[#choices + 1] = {
			id = "disasm_section",
			input = row.name,
			label = "Disassemble section: " .. row.name,
		}
	end

	return choices
end

-- Read once, then parse in scheduled batches.
-- The returned function cancels the outstanding work
function M.load(item, kind, reader, callback)
	assert(kind == "symbols" or kind == "sections" or kind == "segments")

	local cancelled = false
	local job

	local function finish(rows, err)
		if not cancelled then
			callback(rows, err)
		end
	end

	local err

	job, err = runner.run({
		reader,
		({
			symbols = "-sW",
			sections = "-SW",
			segments = "-lW",
		})[kind],
		item.path,
	}, function(result)
		if cancelled then
			return
		end

		if result.code ~= 0 or result.signal ~= 0
			or result.stdout_error or result.stderr_error then

			finish(nil, "Index reader failed: " .. (result.stderr or ""))

			return
		end

		-- never silently treat a truncated index as complete
		if result.stdout_truncated then
			finish(nil, "Index exceeds 96MiB or 1,000,000 output lines; no partial index used")
			return
		end

		local expected

		if kind == "segments" then
			expected = tonumber(
				result.stdout:match("There %a+ (%d+) program header")
			)

			if result.stdout:find("no program headers", 1, true) then
				expected = 0
			end

			if expected == nil then
				finish(nil, "Unrecognized program header count")
				return
			end
		end

		local next_line = result.stdout:gmatch("[^\n]+")
		local parse = parser(kind)

		local rows = {}
		local section_names = {}

		local function batch()
			if cancelled then
				return
			end

			for _ = 1, 2000 do
				local line = next_line()

				if not line then
					if expected and #rows ~= expected then
						finish(nil, "Program header count mismatch")

					elseif not artifact.same(item, artifact.identify(item.path)) then
						finish(nil, "Artifact changed while indexing")
					else
						finish(rows)
					end

					return
				end

				local row, reason = parse(line)

				if reason then
					finish(nil, reason)
					return
				end

				if row then
					if kind == "sections" then
						local previous = section_names[row.name]

						if previous then
							previous.duplicate_name = true
							row.duplicate_name = true
						else
							section_names[row.name] = row
						end
					end

					rows[#rows + 1] = row
				end
			end

			vim.schedule(batch)
		end

		batch()
	end, {
		stdout_bytes = 96 * 1024 * 1024,
		stdout_lines = 1000000,
		timeout = 60000,
	})

	if not job then
		vim.schedule(function()
			finish(nil, err)
		end)
	end

	return function()
		cancelled = true

		if job and not job:is_closing() then
			job:close()
		end
	end
end

return M

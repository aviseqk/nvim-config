-- This module is the central registry of available inspection operations, with distinction between tools

local M = {}

local analysis = require("systems.artifacts.analysis")

-- these operations use the common GNU/LLVM readelf command-line interface
local elf_actions = {
	-- for ELF structure
	{
		id = "header",
		group = "ELF structure",
		tool = "readelf",
		name = "ELF header",
		args = { "-h" },
	},
	{
		id = "segments",
		group = "ELF structure",
		tool = "readelf",
		name = "Program headers and section mapping",
		label = "Program headers",
		args = { "-lW" },
	},
	{
		id = "sections",
		group = "ELF structure",
		tool = "readelf",
		name = "Section headers",
		args = { "-SW" },
	},
	{
		id = "relocations",
		group = "ELF structure",
		tool = "readelf",
		name = "Relocations",
		args = { "-rW" },
	},
	{
		id = "dynamic",
		group = "ELF structure",
		tool = "readelf",
		name = "Dynamic section",
		args = { "-dW" },
	},
	{
		id = "notes",
		group = "ELF structure",
		tool = "readelf",
		name = "Notes",
		args = { "-n" },
	},
	{
		id = "architecture",
		group = "ELF structure",
		tool = "readelf",
		name = "Architecture information",
		args = { "-A" },
	},

	-- for Symbols
	{
		id = "symbols",
		group = "Symbols",
		tool = "readelf",
		name = "Symbol table",
		args = { "-sW" },
	},
	{
		id = "dynamic_symbols",
		group = "Symbols",
		tool = "readelf",
		name = "Dynamic symbols",
		args = { "--dyn-syms", "-W" },
	},
	{
		id = "nm_all",
		group = "Symbols",
		tool = "nm",
		name = "All symbols (by address)",
		args = { "-n" },
	},
	{
		id = "nm_defined",
		group = "Symbols",
		tool = "nm",
		name = "Defined symbols",
		args = { "-n", "--defined-only" },
	},
	{
		id = "nm_undefined",
		group = "Symbols",
		tool = "nm",
		name = "Undefined symbols",
		args = { "-u" },
	},
	{
		id = "nm_sizes",
		group = "Symbols",
		tool = "nm",
		name = "Symbols by size",
		args = { "-S", "--size-sort" },
	},

	-- for Disassembly
	{
		id = "disasm",
		group = "Disassembly",
		tool = "objdump",
		name = "Executable Sections",
		args = { "-d" },
	},
	{
		id = "disasm_all",
		group = "Disassembly",
		tool = "objdump",
		name = "All Sections",
		args = { "-D" },
	},
	{
		id = "disasm_section",
		group = "Disassembly",
		tool = "objdump",
		name = "Disassemble section",
		args = { "-d" },
		input = "section",
	},
	{
		id = "disasm_symbol",
		group = "Disassembly",
		tool = "objdump",
		name = "Disassemble symbol",
		args = { "-d" },
		input = "symbol",
	},
	{
		id = "disasm_range",
		group = "Disassembly",
		tool = "objdump",
		name = "Disassemble address range",
		args = { "-d" },
		input = "range",
	},

	-- for Debug information
	{
		id = "addr2line",
		group = "Debug information",
		tool = "addr2line",
		name = "Address to source",
		args = { "-a", "-f", "-C", "-i" },
		input = "address",
	},

	-- for Memory layout
	{
		id = "mem_summary",
		group = "Memory layout",
		tool = "readelf",
		name = "Loadable memory overview",
		args = {},
		structured = true,
	},
	{
		id = "mem_section",
		group = "Memory layout",
		tool = "readelf",
		name = "Section details",
		args = {},
		input = "index",
		structured = true,
	},
	{
		id = "mem_segment",
		group = "Memory layout",
		tool = "readelf",
		name = "Segment details",
		args = {},
		input = "index",
		structured = true,
	},
	{
		id = "mem_address",
		group = "Memory layout",
		tool = "readelf",
		name = "Linked address lookup",
		args = {},
		input = "address",
		structured = true,
	},
	{
		id = "mem_offset",
		group = "Memory layout",
		tool = "readelf",
		name = "File offset lookup",
		args = {},
		input = "address",
		structured = true,
	},
	{
		id = "mem_symbols",
		group = "Memory layout",
		tool = "readelf",
		name = "Symbols in section",
		args = {},
		input = "index",
		structured = true,
	},
	{
		id = "mem_bytes",
		group = "Memory layout",
		tool = "readelf",
		name = "File byte window",
		args = {},
		input = "range",
		structured = true,
	},
	{
		id = "size_summary",
		group = "Memory layout",
		tool = "size",
		name = "Size summary",
		args = { "-B" },
	},
	{
		id = "size_sections",
		group = "Memory layout",
		tool = "size",
		name = "Section sizes (hex)",
		args = { "-A", "-x" },
	},
	{
		id = "hex_section",
		group = "Memory layout",
		tool = "readelf",
		name = "Hex dump section",
		args = {},
		input = "section",
	},

	-- for Content
	{
		id = "strings",
		group = "Content",
		tool = "strings",
		name = "Printable strings",
		args = { "-a", "-t", "x", "-n", "6" },
	},
}

function M.list(item)
	if item.format == "elf" then
		return elf_actions
	end

	return {}
end

function M.normalize(action, input)
	if not action.input then
		return nil
	end

	if type(input) ~= "string"
	    or input:find("[%z\r\n]") then
		return nil, "Invalid inspection input"
	end

	local value = vim.trim(input)

	if action.input == "index" then
		if value:match("^%d+$") and #value <= 9 then
			return tostring(tonumber(value))
		end

		return nil, "Enter a decimal ELF table index"
	end

	if action.input == "section" then
		if value == "" then
			return nil, "Enter an ELF section name"
		end

		return value
	end

	if action.input == "symbol" then
		if analysis.symbol(value) then
			return value
		end

		return nil,
		    "Enter a raw symbol name (no spaces or commas)"
	end

	if action.input == "range" then
		return analysis.range(value)
	end

	if action.input == "address" then
		local address = analysis.address(value)

		if address then
			return address
		end

		return nil,
		    "Enter a hexadecimal address (upto 16 digits)"
	end

	return nil, "Unknown inspection input type"
end

function M.by_id(item, id)
	for _, action in ipairs(M.list(item)) do
		if action.id == id then
			return action
		end
	end
end

function M.objdump_flavor(version)
	if version:find("LLVM", 1, true) then
		return "llvm"
	end

	if version:find("GNU objdump", 1, true) then
		return "gnu"
	end
end

function M.argv(action, item, executable, input, flavor)
	if action.structured then
		return nil, "Structured inspection has no single command"
	end

	local argv = { executable }

	vim.list_extend(argv, action.args)

	local value, err = M.normalize(action, input)

	if err then
		return nil, err
	end

	if action.input == "address" then
		vim.list_extend(argv, {
			"-e",
			item.path,
			value,
		})
	else
		if action.id == "disasm_section" then
			argv[#argv + 1] = "--section=" .. value
		elseif action.id == "disasm_symbol" then
			if flavor == "gnu" then
				argv[#argv + 1] = "--disassemble=" .. value
			elseif flavor == "llvm" then
				argv[#argv + 1] = "--disassemble-symbols=" .. value
			else
				return nil, "Unknown objdump impl for symbol disassembly"
			end
		elseif action.id == "disasm_range" then
			if type(value) ~= "string" then
				return nil, "Missing disassembly address range"
			end

			local start, stop =
			    value:match("(%S+) (%S+)$")

			if not start or not stop then
				return nil, "Invalid disassembly address range"
			end

			vim.list_extend(argv, {
				"--start-address=" .. start,
				"--stop-address=" .. stop,
			})
		elseif action.id == "hex_section" then
			argv[#argv + 1] = "--hex-dump=" .. value
		end

		argv[#argv + 1] = item.path
	end

	return argv
end

return M

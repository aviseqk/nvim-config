-- This module is the central registry of available inspection operations, with distinction between tools

local M = {}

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

	if action.input == "section" then
		if value == "" then
			return nil, "Enter an ELF section name"
		end

		return value
	end

	-- preserve 64-bit addresses exactly and safely
	-- NOTE: never convert addresses through Lua numbers
	local hex = value:gsub("^0[xX]", "")

	if #hex == 0
		or #hex > 16
		or not hex:match("^[0-9a-fA-F]+$") then

		return nil, "Enter a hexadecimal address(upto 16 digits)"
	end

	return "0x" .. hex:lower()
end

function M.argv(action, item, executable, input)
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

		elseif action.id == "hex_section" then
			argv[#argv + 1] = "--hex-dump=" .. value
		end

		argv[#argv + 1] = item.path
	end

	return argv
end

return M

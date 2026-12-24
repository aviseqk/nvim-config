local M = {}

-- these operations use the common GNU/LLVM readelf command-line interface
local elf_actions = {
	{
		id = "header",
		name = "ELF header",
		args = { "-h" },
	},
	{
		id = "segments",
		name = "Program headers and section mapping",
		args = { "-lW" },
	},
	{
		id = "sections",
		name = "Section headers",
		args = { "-SW" },
	},
	{
		id = "symbols",
		name = "Symbol table",
		args = { "-sW" },
	},
	{
		id = "dynamic_symbols",
		name = "Dynamic symbols",
		args = { "--dyn-syms", "-W" },
	},
	{
		id = "relocations",
		name = "Relocations",
		args = { "-rW" },
	},
	{
		id = "dynamic",
		name = "Dynamic section",
		args = { "-dW" },
	},
	{
		id = "notes",
		name = "Notes",
		args = { "-n" },
	},
	{
		id = "architecture",
		name = "Architecture information",
		args = { "-A" },
	},
}

function M.list(item)
	if item.format == "elf" then
		return elf_actions
	end

	return {}
end

function M.argv(action, item, reader)
	local argv = { reader }

	vim.list_extend(argv, action.args)

	argv[#argv + 1] = item.path

	return argv
end

return M

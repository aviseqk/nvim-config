local M = {}

M.languages = {
	"c",
	"cpp",
	"asm",
	"make",
	"bash",
	"devicetree",
	"kconfig",
	"linkerscript",
}

M.toolchain = {
	compiler = "gcc",
	assembler = "as",
	linker = "ld",
	debugger = "gdb",
	build = "make",
}

return M

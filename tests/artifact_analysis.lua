-- This test will exercise the actual connected analysis workflow, rather than merely verifying that our generated command arguments are valid.

-- It will:
-- Compile a native C executable with DWARF information.
-- Extract a symbol from nm.
-- Follow the symbol to an exact disassembly range.
-- Follow a disassembled instruction to addr2line.
-- Open the actual corresponding source file.
-- Follow a readelf symbol to named disassembly.
-- Repeat using LLVM, when installed.
-- Optionally build a high-address AArch64 fixture using cross Binutils.
-- Verify that changing an artifact invalidates an outstanding selection.

-- Run from the configuration root.
vim.opt.runtimepath:prepend(vim.fn.getcwd())

local api = vim.api
local analysis = require("systems.artifacts.analysis")
local actions = require("systems.artifacts.actions")
local artifact = require("systems.artifacts.artifact")
local inspector = require("systems.artifacts")

local dir = vim.fn.tempname()

assert(vim.fn.mkdir(dir, "p") == 1)

local function text()
	return table.concat(
		api.nvim_buf_get_lines(0, 0, -1, false),
		"\n"
	)
end

local function key(k)
	api.nvim_feedkeys(vim.keycode(k), "mx", false)
end

local function ready(name)
	assert(vim.wait(12000, function()
		local t = text()

		return t:find(
			"Action: " .. name .. "\n",
			1,
			true
		) and t:find("Exit: 0", 1, true)
	end, 10), text())
end

local function row_where(predicate)
	for i, line in ipairs(
		api.nvim_buf_get_lines(0, 0, -1, false)
	) do
		if predicate(line) then
			api.nvim_win_set_cursor(0, { i, 0 })
			return line
		end
	end

	error("Matching row not found:\n" .. text())
end

local function select_line(value)
	row_where(function(line)
		return line:find(value, 1, true)
	end)

	key("<CR>")
end

local function navigate(name)
	key("a")

	row_where(function(line)
		return line:match("^%s*>?%s*(.-)%s*$") == name
	end)

	key("<CR>")
end

local function run(argv)
	local result =
		vim.system(argv, { text = true }):wait()

	assert(result.code == 0, result.stderr)

	return result.stdout
end

local function exercise(
	elf,
	source,
	expected,
	tools,
	check_stale
)
	inspector.setup({ tools = tools })

	vim.cmd(
		"ArtifactInspect " .. vim.fn.fnameescape(elf)
	)

	ready("ELF header")

	-- Metadata rows must not generate action menus.
	key("gg")
	key("<CR>")

	assert(vim.bo.filetype == "artifactinspect")

	navigate("Symbols by size")
	ready("Symbols by size")

	local action = actions.by_id(
		artifact.identify(elf),
		"nm_sizes"
	)

	local line = row_where(function(l)
		return l:match("%sfixture_probe$")
	end)

	local ctx = assert(
		analysis.selection(action, line)
	)

	if expected then
		assert(
			ctx.address == expected,
			vim.inspect(ctx)
		)
	end

	-- Cancel the connected-action picker.
	key("<CR>")

	assert(vim.bo.filetype == "artifactpicker")

	key("<Esc>")

	assert(vim.bo.filetype == "artifactinspect")

	-- Follow the symbol's exact address range.
	key("<CR>")
	select_line("Disassemble symbol range:")

	ready("Disassemble address range")

	assert(text():find("--start-address=", 1, true))
	assert(text():find("<fixture_probe>:", 1, true))

	-- Follow a particular instruction to addr2line.
	row_where(function(l)
		return l:match("^%s*%x+:%s+%x+%s")
	end)

	key("<CR>")
	select_line("Address to source:")

	ready("Address to source")

	assert(
		text():find(source .. ":", 1, true),
		text()
	)

	-- Open the resulting source location.
	local source_row = row_where(function(l)
		return analysis.source(l) ~= nil
	end)

	local _, lnum = analysis.source(source_row)

	key("<CR>")

	assert(api.nvim_buf_get_name(0) == source)
	assert(api.nvim_win_get_cursor(0)[1] == lnum)

	vim.cmd("tabclose")

	-- Follow a readelf symbol to named disassembly.
	navigate("Symbol table")
	ready("Symbol table")

	row_where(function(l)
		return l:match("%sfixture_probe$")
	end)

	key("<CR>")
	select_line("Disassemble by name:")

	ready("Disassemble symbol")

	assert(text():find("<fixture_probe>:", 1, true))
	assert(text():find("From: symbols", 1, true))

	if check_stale then
		navigate("All symbols (by address)")
		ready("All symbols (by address)")

		row_where(function(l)
			return l:match("%sfixture_probe$")
		end)

		key("<CR>")

		assert(vim.bo.filetype == "artifactpicker")

		local notify, warning = vim.notify

		vim.notify = function(msg)
			warning = msg
		end

		-- Change the disposable artifact while
		-- the connected action picker is open.
		vim.fn.writefile({ "changed" }, elf, "a")

		select_line("Address to source:")

		vim.notify = notify

		assert(
			warning
			and warning:find("Artifact changed", 1, true)
		)

		assert(text():find(
			"Action: All symbols (by address)",
			1,
			true
		))
	end

	key("q")
end

local function test()
	-- Exact high-address arithmetic.
	assert(
		analysis.add("0xffff8000800000ff", "1")
		== "0xffff800080000100"
	)

	assert(
		not analysis.add("ffffffffffffffff", "1")
	)

	assert(
		analysis.range(
			"FFFF800080000000 ffff800080000004"
		)
		== "0xffff800080000000 0xffff800080000004"
	)

	assert(
		not analysis.range("0x10 0000000000000010")
	)

	assert(not analysis.range("0x20 0x10"))

	assert(
		not analysis.range("0x1 10000000000000000")
	)

	assert(not analysis.symbol("one,two"))

	assert(
		not analysis.selection(
			{ id = "nm_all" },
			"                 U printf"
		)
	)

	local ctx = assert(
		analysis.selection(
			{ id = "symbols" },
			"  1: ffff800080000000 32 FUNC GLOBAL DEFAULT 1 fixture_probe"
		)
	)

	assert(
		analysis.add(ctx.address, ctx.size)
		== "0xffff800080000020"
	)

	-- Native executable with debugging information.
	local source = dir .. "/fixture.c"
	local elf = dir .. "/fixture elf"

	vim.fn.writefile({
		"int fixture_probe(void) { return 42; }",
		"int main(void) { return fixture_probe(); }",
	}, source)

	run({
		"cc",
		"-g",
		"-O0",
		"-o",
		elf,
		source,
	})

	exercise(elf, source, nil, {}, false)

	-- Exercise LLVM independently when available.
	local llvm = {}

	for _, family in ipairs({
		"readelf",
		"nm",
		"objdump",
		"addr2line",
	}) do
		llvm[family] = vim.fn.exepath(
			"llvm-" .. family
		)
	end

	local have_llvm = not vim.tbl_contains(
		vim.tbl_values(llvm),
		""
	)

	if have_llvm then
		exercise(elf, source, nil, llvm, false)
	end

	-- Optional high-address AArch64 executable.
	for _, prefix in ipairs({
		"aarch64-none-linux-gnu-",
		"aarch64-linux-gnu-",
		"aarch64-none-elf-",
	}) do
		local cross = {}

		for _, family in ipairs({
			"readelf",
			"nm",
			"objdump",
			"addr2line",
		}) do
			cross[family] = vim.fn.exepath(
				prefix .. family
			)
		end

		if not vim.tbl_contains(
				vim.tbl_values(cross), ""
			)
			and vim.fn.executable(prefix .. "as") == 1
			and vim.fn.executable(prefix .. "ld") == 1 then

			local asm = dir .. "/probe.S"
			local obj = dir .. "/probe.o"
			local linked = dir .. "/probe.elf"

			vim.fn.writefile({
				".text",
				".global fixture_probe",
				".type fixture_probe, %function",
				"fixture_probe:",
				"  nop",
				"  ret",
				".size fixture_probe, .-fixture_probe",
			}, asm)

			run({
				prefix .. "as",
				"-g",
				"-o",
				obj,
				asm,
			})

			run({
				prefix .. "ld",
				"-Ttext=0xffff800080000000",
				"-e",
				"fixture_probe",
				"-o",
				linked,
				obj,
			})

			exercise(
				linked,
				asm,
				"0xffff800080000000",
				cross,
				false
			)

			if have_llvm then
				exercise(
					linked,
					asm,
					"0xffff800080000000",
					llvm,
					false
				)
			end

			print(
				"AArch64 high-address connected analysis passed"
			)

			break
		end
	end

	-- Run the stale-artifact test last because
	-- the test intentionally modifies the fixture.
	exercise(elf, source, nil, {}, true)
end

local ok, err = xpcall(test, debug.traceback)

vim.fn.delete(dir, "rf")

assert(ok, err)

print("Artifact connected analysis tests passed")

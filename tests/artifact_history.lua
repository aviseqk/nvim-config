vim.opt.runtimepath:prepend(vim.fn.getcwd())

local api = vim.api

local inspector = require("systems.artifacts")
local runner = require("systems.artifacts.runner")
local history = require("systems.artifacts.history")

local dir = vim.fn.tempname()

vim.fn.mkdir(dir, "p")

local function text()
	return table.concat(
		api.nvim_buf_get_lines(0, 0, -1, false),
		"\n"
	)
end

local function key(k)
	api.nvim_feedkeys(vim.keycode(k), "mx", false)
end

local function ready(action, position)
	assert(vim.wait(12000, function()
		local t = text()

		return t:find(
			"Action: " .. action .. "\n",
			1, true
		)
			and t:find("Exit: 0", 1, true)
			and t:find(
				"History: " .. position .. "\n",
				1, true
			)
	end, 10), text())
end

local function select_line(value)
	for i, line in ipairs(
		api.nvim_buf_get_lines(0, 0, -1, false)
	) do
		if line:find(value, 1, true) then
			api.nvim_win_set_cursor(0, { i, 0 })
			return
		end
	end

	error("Missing row: " .. value .. "\n" .. text())
end

local function choose(value)
	select_line(value)
	key("<CR>")
end

local function navigate(name, input)
	key("a")

	local old = vim.ui.input

	if input then
		vim.ui.input = function(_, callback)
			callback(input)
		end
	end

	choose(name)

	vim.ui.input = old
end

local original_run = runner.run
local original_notify = vim.notify
local original_input = vim.ui.input

local runs = 0
local slow = false

-- Count external tool invocations and simulate
-- one deliberately slow operation.
runner.run = function(argv, callback, opts)
	runs = runs + 1

	if slow then
		slow = false

		return original_run(
			{ "sleep", "2" },
			callback,
			opts
		)
	end

	return original_run(argv, callback, opts)
end

local function test()
	-- History capacity and replacement semantics.
	local h = history.new(2)

	h.record({ id = 1 })
	h.record({ id = 2 })
	h.record({ id = 3 })

	assert(#h.entries == 2)
	assert(h.current().id == 3)
	assert(h.step(-1).id == 2)

	h.record({ id = 4 }, true)

	assert(h.current().id == 4)
	assert(#h.entries == 2)
	assert(h.step(1).id == 3)

	h.clear()

	assert(h.index == 0 and not h.current())

	-- Build a disposable executable with debug information.
	local source = dir .. "/fixture.c"
	local elf = dir .. "/fixture"

	vim.fn.writefile({
		"int fixture_probe(void) { return 42; }",
		"int main(void) { return fixture_probe(); }",
	}, source)

	local build = vim.system({
		"cc",
		"-g",
		"-O0",
		"-o",
		elf,
		source,
	}):wait()

	assert(build.code == 0, build.stderr)

	inspector.setup({})

	vim.cmd(
		"ArtifactInspect " .. vim.fn.fnameescape(elf)
	)

	ready("ELF header", "1/1")

	navigate("Symbols by size")

	ready("Symbols by size", "2/2")

	select_line("fixture_probe")

	local symbol_view = vim.fn.winsaveview()

	key("<CR>")
	choose("Disassemble symbol range:")

	ready("Disassemble address range", "3/3")

	select_line("<fixture_probe>:")

	local disasm_view = vim.fn.winsaveview()

	key("<CR>")
	choose("Address to source:")

	ready("Address to source", "4/4")

	local first_input = assert(
		text():match("Input: (0x%x+)")
	)

	local before = runs

	-- Backwards navigation.
	key("<C-o>")

	ready("Disassemble address range", "3/4")

	assert(vim.deep_equal(
		disasm_view,
		vim.fn.winsaveview()
	))

	key("[h")

	ready("Symbols by size", "2/4")

	assert(vim.deep_equal(
		symbol_view,
		vim.fn.winsaveview()
	))

	-- Forward navigation.
	key("]h")
	ready("Disassemble address range", "3/4")

	key("]h")
	ready("Address to source", "4/4")

	assert(
		runs == before,
		"History unexpectedly ran a tool"
	)

	-- Select the same action with a different input.
	navigate("Address to source", "0x0")

	ready("Address to source", "5/5")

	-- Refresh the historical report using its original input.
	key("[h")
	ready("Address to source", "4/5")

	key("r")
	ready("Address to source", "4/5")

	assert(text():find(
		"Input: " .. first_input .. "\n",
		1, true
	))

	-- Start a different investigation branch.
	key("[h")
	ready("Disassemble address range", "3/5")

	navigate("Section headers")

	ready("Section headers", "4/4")

	key("]h")
	ready("Section headers", "4/4")

	-- A running inspection can be cancelled by Back.
	slow = true

	navigate("ELF header")

	assert(text():find("(running)", 1, true))

	key("[h")

	ready("Section headers", "4/4")

	-- A changed artifact invalidates the previous history.
	local warning

	vim.notify = function(message)
		warning = message
	end

	vim.fn.writefile(
		{ "changed" },
		elf,
		"a"
	)

	key("[h")

	assert(
		warning
		and warning:find("Artifact changed", 1, true)
	)

	ready("Section headers", "4/4")

	key("r")

	ready("Section headers", "1/1")

	key("q")
end

local ok, err = xpcall(test, debug.traceback)

runner.run = original_run
vim.notify = original_notify
vim.ui.input = original_input

vim.fn.delete(dir, "rf")

assert(ok, err)

print("Artifact history tests passed")

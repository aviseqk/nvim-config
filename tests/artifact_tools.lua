-- Run from the Neovim configuration root.
vim.opt.runtimepath:prepend(vim.fn.getcwd())

local api = vim.api

local actions = require("systems.artifacts.actions")
local artifact = require("systems.artifacts.artifact")
local inspector = require("systems.artifacts")
local runner = require("systems.artifacts.runner")
local tools = require("systems.artifacts.tools")

local dir = vim.fn.tempname()

assert(vim.fn.mkdir(dir, "p") == 1)

local function text()
	return table.concat(
		api.nvim_buf_get_lines(0, 0, -1, false),
		"\n"
	)
end

local function ready()
	assert(vim.wait(12000, function()
		return text():find("Exit: 0", 1, true) ~= nil
	end, 10), text())
end

local function key(lhs)
	api.nvim_feedkeys(
		vim.keycode(lhs),
		"mx",
		false
	)
end

local function execute(argv)
	local result

	local job, err = runner.run(argv, function(r)
		result = r
	end)

	assert(job, err)

	assert(vim.wait(12000, function()
		return result ~= nil
	end, 10))

	assert(
		result.code == 0 and result.signal == 0,
		vim.inspect({
			argv = argv,
			result = result,
		})
	)

	return result.stdout
end

local function choose(action, input)
	key("a")

	assert(vim.bo.filetype == "artifactnav")

	local row

	for nr, line in ipairs(
		api.nvim_buf_get_lines(0, 0, -1, false)
	) do
		if line:match("^%s*>?%s*(.-)%s*$")
		    == (action.label or action.name) then
			row = nr
			break
		end
	end

	assert(row, action.name)

	api.nvim_win_set_cursor(0, { row, 0 })

	local old = vim.ui.input

	vim.ui.input = function(_, cb)
		cb(input)
	end

	key("<CR>")

	vim.ui.input = old
end

local function test()
	local src = dir .. "/fixture.c"
	local elf = dir .. "/fixture elf"

	vim.fn.writefile({
		"#include <stdio.h>",
		'int fixture_probe(void) { return puts("artifact_fixture_marker"); }',
		"int main(void) { return fixture_probe(); }",
	}, src)

	local cc = vim.fn.exepath("cc")

	assert(
		cc ~= "",
		"This integration test requires a native C compiler (cc)"
	)

	local built = vim.system({
		cc,
		"-g",
		"-O0",
		"-o",
		elf,
		src,
	}, {
		text = true,
	}):wait()

	assert(built.code == 0, built.stderr)

	local item = assert(artifact.identify(elf))

	local by_id = {}

	for _, action in ipairs(actions.list(item)) do
		by_id[action.id] = action
	end

	local external = vim.tbl_filter(function(action)
		return not action.structured
	end, actions.list(item))

	assert(#external == 23)

	local nm = assert(tools.resolve(item, "nm", {}))

	local symbols = execute({
		nm,
		"-n",
		elf,
	})

	local address = assert(
		symbols:match("(%x+)%s+%a%s+fixture_probe"),
		symbols
	)

	-- Verify exact 64-bit hexadecimal address handling.
	assert(
		actions.normalize(
			by_id.addr2line,
			"FFFF800080000000"
		) == "0xffff800080000000"
	)

	assert(
		not actions.normalize(
			by_id.addr2line,
			"0x1;exit"
		)
	)

	assert(
		not actions.normalize(
			by_id.addr2line,
			"10000000000000000"
		)
	)

	local argv = assert(actions.argv(
		by_id.addr2line,
		item,
		"addr2line",
		"ffff800080000000"
	))

	assert(argv[#argv] == "0xffff800080000000")
	assert(argv[#argv - 1] == item.path)

	-- Exercise every action against the native fixture and optional LLVM.
	for _, action in ipairs(external) do
		local exe = assert(
			tools.resolve(item, action.tool, {})
		)

		local inputs = {
			address = address,
			section = ".text",
			symbol = "fixture_probe",

			range = address .. " " .. assert(
				require("systems.artifacts.analysis").add(
					address,
					"40"
				)
			),
		}

		local value = inputs[action.input]

		local function argv(tool)
			local flavor

			if action.id == "disasm_symbol" then
				flavor = assert(
					actions.objdump_flavor(
						execute({ tool, "--version" })
					)
				)
			end

			return assert(
				actions.argv(
					action,
					item,
					tool,
					value,
					flavor
				)
			)
		end

		local out = execute(argv(exe))

		if action.id == "disasm_symbol"
		    or action.id == "disasm_range" then
			assert(out:find("fixture_probe", 1, true), out)
		end

		if action.id == "addr2line" then
			assert(out:find("fixture.c:", 1, true), out)
		end

		if action.id == "strings" then
			assert(
				out:find("artifact_fixture_marker", 1, true),
				out
			)
		end

		local llvm =
		    vim.fn.exepath("llvm-" .. action.tool)

		if llvm ~= "" and llvm ~= exe then
			local llvm_out = execute(argv(llvm))

			if action.id == "disasm_symbol"
			    or action.id == "disasm_range" then
				assert(
					llvm_out:find("fixture_probe", 1, true),
					llvm_out
				)
			end

			if action.id == "addr2line" then
				assert(
					llvm_out:find("fixture.c:", 1, true),
					llvm_out
				)
			end
		end
	end

	-- Verify correct UI dispatch and remembered selections.
	inspector.setup()

	vim.cmd(
		"ArtifactInspect " .. vim.fn.fnameescape(elf)
	)

	ready()

	local initial = text():match("Reader: ([^\n]+)")

	choose(by_id.disasm_section, ".text")

	ready()

	assert(text():find("Tool: objdump", 1, true))
	assert(text():find("Input: .text", 1, true))

	local first_objdump =
	    text():match("Reader: ([^\n]+)")

	local choices =
	    tools.candidates(item, "objdump", {})

	if #choices > 1 then
		key("t")

		assert(vim.bo.filetype == "artifactpicker")

		api.nvim_win_set_cursor(0, { 2, 0 })

		key("<CR>")

		ready()

		assert(
			text():find(
				"Reader: " .. choices[2],
				1,
				true
			)
		)

		first_objdump = choices[2]
	end

	choose(by_id.addr2line, address)

	ready()

	assert(text():find("fixture.c:", 1, true))

	-- Refresh must reuse the last address.
	key("r")

	ready()

	assert(text():find("fixture.c:", 1, true))

	-- Returning to readelf preserves its executable.
	choose(by_id.header)

	ready()

	assert(
		text():find("Reader: " .. initial, 1, true)
	)

	-- Returning to disassembly preserves its executable.
	choose(by_id.disasm_section, ".text")

	ready()

	assert(
		text():find("Reader: " .. first_objdump, 1, true)
	)

	key("q")

	-- An invalid configured executable must only
	-- affect its associated tool family.
	inspector.setup({
		tools = {
			objdump = dir .. "/missing",
		},
	})

	vim.cmd(
		"ArtifactInspect " .. vim.fn.fnameescape(elf)
	)

	ready()

	choose(by_id.disasm)

	assert(
		text():find(
			"Configured objdump unavailable",
			1,
			true
		),
		text()
	)

	choose(by_id.header)

	ready()

	key("q")
end

local ok, err = xpcall(test, debug.traceback)

vim.fn.delete(dir, "rf")

assert(ok, err)

print("Artifact multi-tool tests passed (23 actions)")

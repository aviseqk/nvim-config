vim.opt.runtimepath:prepend(vim.fn.getcwd())

local api = vim.api

local artifact = require("systems.artifacts.artifact")
local index = require("systems.artifacts.index")
local inspector = require("systems.artifacts")
local runner = require("systems.artifacts.runner")

local dir = vim.fn.tempname()

vim.fn.mkdir(dir, "p")

local function load(item, kind, reader)
	local done, rows, err

	index.load(item, kind, reader, function(result, reason)
		rows = result
		err = reason
		done = true
	end)

	assert(vim.wait(30000, function()
		return done
	end))

	assert(rows, err)

	return rows
end

local function key(k)
	api.nvim_feedkeys(vim.keycode(k), "mx", false)
end

local function wait_for(fn)
	assert(
		vim.wait(15000, fn, 10),
		"Timed out waiting for inspector"
	)
end

local function text(buf)
	return table.concat(
		api.nvim_buf_get_lines(buf or 0, 0, -1, false),
		"\n"
	)
end

local function ready(name, history)
	wait_for(function()
		return text():find(
			"Action: " .. name .. "\n", 1, true
		)
			and text():find("Exit: 0", 1, true)
			and text():find(
				"History: " .. history .. "\n", 1, true
			)
	end)
end

local function find_buffer(ft)
	for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
		local buf = api.nvim_win_get_buf(win)

		if vim.bo[buf].filetype == ft then
			return buf
		end
	end
end

local function query(value, expected)
	wait_for(function()
		return vim.bo.filetype == "artifactsearch"
	end)

	local buf = api.nvim_get_current_buf()

	api.nvim_buf_set_lines(buf, 0, -1, false, {
		value,
	})

	api.nvim_exec_autocmds("TextChanged", {
		buffer = buf,
	})

	wait_for(function()
		local results = find_buffer("artifactsearchresults")

		return results
			and text(results):find(expected, 1, true)
	end)
end

local function choose(value)
	for i, line in ipairs(
		api.nvim_buf_get_lines(0, 0, -1, false)
	) do
		if line:find(value, 1, true) then
			api.nvim_win_set_cursor(0, { i, 0 })

			key("<CR>")

			return
		end
	end

	error("Missing choice: " .. value .. "\n" .. text())
end

local function test()
	local source = dir .. "/fixture.c"
	local elf = dir .. "/fixture"

	local lines = {
		"int fixture_probe(void) { return 42; }",
		"int main(void) { return fixture_probe(); }",
	}

	-- Create more symbols than our ordinary report can display.
	for i = 1, 21000 do
		lines[#lines + 1] =
			("int search_item_%05d;"):format(i)
	end

	vim.fn.writefile(lines, source)

	local build = vim.system({
		"cc",
		"-g",
		"-O0",
		"-o",
		elf,
		source,
	}):wait()

	assert(build.code == 0, build.stderr)

	local item = assert(artifact.identify(elf))
	local reader = vim.fn.exepath("readelf")

	assert(reader ~= "")

	local rows = load(item, "symbols", reader)

	assert(
		#rows > 20000,
		"Index must exceed report limit"
	)

	local target = rows[#rows]

	assert(target.name ~= "")

	-- The final indexed symbol must not be present
	-- in the ordinary report's captured prefix.
	local report

	assert(runner.run({
		reader,
		"-sW",
		elf,
	}, function(result)
		report = result
	end))

	wait_for(function()
		return report ~= nil
	end)

	assert(report.stdout_truncated)

	assert(not report.stdout:find(
		target.raw,
		1,
		true
	))

	-- Section discovery.
	local sections = load(item, "sections", reader)

	assert(vim.tbl_contains(
		vim.tbl_map(function(row)
			return row.name
		end, sections),
		".text"
	))

	-- GNU/LLVM interoperability.
	local llvm = vim.fn.exepath("llvm-readelf")

	if llvm ~= "" then
		assert(#load(item, "symbols", llvm) == #rows)
		assert(#load(item, "sections", llvm) == #sections)
	end

	inspector.setup({
		readelf = reader,
	})

	vim.cmd("ArtifactInspect " .. elf)

	ready("ELF header", "1/1")

	-- Searchable action palette.
	key("ga")

	query("section headers", "Section headers")

	key("<CR>")

	ready("Section headers", "2/2")

	-- Search beyond ordinary report truncation.
	key("gs")

	query(target.name, target.name)

	key("<Esc>")

	ready("Section headers", "2/2")

	-- Search a symbol and start connected analysis.
	key("gs")

	query("fixture_probe FUNC", "fixture_probe")

	key("<CR>")

	choose("Disassemble symbol range:")

	ready("Disassemble address range", "3/3")

	assert(text():find("fixture_probe", 1, true))

	key("[h")

	ready("Section headers", "2/3")

	-- Search sections and inspect their contents.
	key("gS")

	query(".text PROGBITS", ".text")

	key("<CR>")

	choose("Hex dump section:")

	ready("Hex dump section", "3/3")

	assert(text():find("Hex dump of section", 1, true))

	key("[h")

	ready("Section headers", "2/3")

	-- Change the disposable artifact after opening the index.
	key("gs")

	query("fixture_probe FUNC", "fixture_probe")

	vim.fn.writefile({ "changed" }, elf, "a")

	key("<CR>")

	-- The stale selection must not create another report.
	ready("Section headers", "2/3")

	key("q")
end

local ok, err = xpcall(test, debug.traceback)

vim.fn.delete(dir, "rf")

assert(ok, err)

print("Artifact index tests passed")

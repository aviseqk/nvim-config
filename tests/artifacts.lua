-- From the configuration root: nvim --clean --headless -l tests/artifacts.lua
vim.opt.runtimepath:prepend(vim.fn.getcwd())
local api = vim.api
local uv = vim.uv
local identify = require("systems.artifacts.artifact").identify
local tools = require("systems.artifacts.tools")
local inspector = require("systems.artifacts")
local dir = vim.fn.tempname()
assert(vim.fn.mkdir(dir, "p") == 1)

local function write(name, bytes)
	local path = dir .. "/" .. name
	local fd = assert(uv.fs_open(path, "w", 384))
	assert(uv.fs_write(fd, bytes, 0) == #bytes)
	assert(uv.fs_close(fd))
	return path
end

local function text()
	return table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
end

local function wait_for(s)
	assert(vim.wait(3000, function()
		return text():find(s, 1, true) ~= nil
	end, 10), text())
end

local function inspect(path)
	vim.cmd("ArtifactInspect " .. vim.fn.fnameescape(path))
	assert(vim.bo.filetype == "artifactinspect")
	assert(not vim.bo.modifiable and not vim.bo.buflisted and not vim.bo.swapfile)
	assert(vim.bo.buftype == "nofile" and vim.bo.bufhidden == "wipe")
end

local function test()
	require("systems").setup()
	assert(vim.fn.exists(":SystemsContext") == 2)
	assert(vim.fn.exists(":ArtifactInspect") == 2)
	assert(not identify(dir))
	assert(not identify(dir .. "/missing"))
	assert(not identify(write("empty", "")))
	assert(not identify(write("partial", "\127ELF")))
	assert(not identify(write("bad", "\127ELF" .. string.rep("\0", 60))))
	local big = "\127ELF\1\2\1" .. string.rep("\0", 11) .. "\0\40" .. string.rep("\0", 32)
	local sample = assert(identify(write("big32", big)))
	assert(sample.machine == "ARM" and sample.endian == "big" and sample.class == "ELF32")
	assert(identify(write("archive", "!<arch>\n")).format == "archive")
	local raw = write("Image", "\0\10\255" .. string.rep("a", 200))
	assert(#identify(raw).bytes == 64)
	inspect(raw)
	assert(text():find("00 0a ff") and not text():find("Reader:"))
	vim.cmd("normal q")

	local elf = dir .. "/object file;$(false)"
	assert(uv.fs_copyfile(vim.v.progpath, elf))
	local original = api.nvim_get_current_buf()
	vim.cmd("lcd " .. vim.fn.fnameescape(dir))
	inspect(vim.fs.basename(elf))
	wait_for("Exit: 0")
	assert(text():find("ELF Header:") and text():find("Machine:"))
	vim.cmd("normal r")
	wait_for("Exit: 0")
	vim.cmd("normal q")
	assert(api.nvim_get_current_buf() == original and vim.fn.getcwd() == dir)

	local readers = tools.readers({})
	assert(#readers > 0)
	for _, reader in ipairs(readers) do
		inspector.setup({ readelf = reader })
		inspect(elf)
		wait_for("Exit: 0")
		assert(text():find("Reader: " .. reader, 1, true))
		vim.cmd("normal q")
	end

	local input = vim.ui.input
	vim.ui.input = function(_, callback)
		callback(elf)
	end
	vim.cmd("ArtifactInspect!")
	assert(vim.bo.filetype == "artifactpicker")
	vim.api.nvim_feedkeys(
		vim.keycode("<CR>"),
		"mx",
		false
	)
	wait_for("Exit: 0")
	vim.cmd("normal q")
	-- Test cancelling the floating reader selector.
	vim.cmd("ArtifactInspect!")
	assert(vim.bo.filetype == "artifactpicker")
	vim.api.nvim_feedkeys(
		vim.keycode("<Esc>"),
		"mx",
		false
	)
	vim.ui.input = input
	assert(api.nvim_get_current_buf() == original)

	local warning
	local notify = vim.notify
	vim.notify = function(msg) warning = msg end
	inspector.setup({ readelf = dir .. "/absent" })
	vim.cmd("ArtifactInspect " .. vim.fn.fnameescape(elf))
	vim.notify = notify
	assert(warning and warning:find("unavailable") and api.nvim_get_current_buf() == original)

	local bad = write("fail", "#!/bin/sh\necho 'bad input' >&2\nexit 2\n")
	assert(uv.fs_chmod(bad, 448))
	inspector.setup({ readelf = bad })
	inspect(elf)
	wait_for("Exit: 2")
	assert(text():find("bad input"))
	vim.cmd("normal q")

	local slow = write("slow", "#!/bin/sh\nexec sleep 2\n")
	assert(uv.fs_chmod(slow, 448))
	inspector.setup({ readelf = slow })
	inspect(elf)
	local report = api.nvim_get_current_buf()
	assert(text():find("Reading ELF header"))
	vim.cmd("normal q")
	vim.wait(100)
	assert(not api.nvim_buf_is_valid(report) and api.nvim_get_current_buf() == original)
	assert(vim.v.errmsg == "", vim.v.errmsg)
	print(("Artifact tests passed (%d discovered readers)"):format(#readers))
end

local ok, err = xpcall(test, debug.traceback)
vim.fn.delete(dir, "rf")
if not ok then error(err) end

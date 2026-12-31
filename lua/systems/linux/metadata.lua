local M = {}

-- Read the configuration metadata of a Linux Build
function M.config(dir)
	local path = vim.fs.joinpath(dir, ".config")

	local ok, lines = pcall(
		vim.fn.readfile, path, "", 50000
	)

	if not ok then
		return {
			config = "missing or unreadable: " .. path
		}
	end

	local data = { config = path, }

	for _, line in ipairs(lines) do
		local cc = line:match(
			'^CONFIG_CC_VERSION_TEXT="(.*)"$'
		)

		if cc then
			data.compiler_at_config_time = cc
		end

		if line == "CONFIG_ARM64=y" then
			data.arch = "arm64"
		end

		if line == "^CONFIG_X86_64=y" then
			data.arch = "x86_64"
		end
	end

	return data
end

-- Read the small generated metadata files.
local function read(dir, name)
	local path = vim.fs.joinpath(dir, name)

	local stat = vim.uv.fs_stat(path)

	if not stat or stat.type ~= "file" or stat.size > 65536 then
		return ""
	end

	local ok, lines = pcall(
		vim.fn.readfile, path, "", 100
	)

	return ok and table.concat(lines, "\n") or ""
end

-- Collect the identity recorded by the Linux build i.e. gen during build
function M.identity(dir)
	local data = M.config(dir)

	local header = read(dir, "include/generated/compile.h")

	data.machine = header:match('UTS_MACHINE%s+"([^"]+)"')

	data.compiler = header:match('LINUX_COMPILER%s+"([^"]+)"')

	data.release = read(dir, "include/config/kernel.release"):match("[^\r\n]+")

	data.uts = read(dir, "include/generated/utsrelease.h"):match('UTS_RELEASE%s+"([^"]+)"')

	return data
end

return M

local M = {}

-- Structural signatures for supported systems projects
local signatures = {
	{
		kind = "linux",
		name = "Linux Kernel",

		files = {
			"Makefile", "Kconfig",
		},

		dirs = {
			"arch", "kernel", "drivers", "init", "scripts",
		},
	},

	{
		kind = "uboot",
		name = "U-Boot",

		files = {
			"Makefile", "Kconfig",
		},

		dirs = {
			"arch", "board", "boot", "cmd", "configs",
		},
	},

	{
		kind = "tfa",
		name = "Trusted Firmware-A",

		files = { "Makefile", },

		dirs = {
			"bl31", "plat", "make_helpers", "fdts",
		},
	},

	{
		kind = "hafnium",
		name = "Hafnium",

		dirs = {
			"project", "src", "inc", "vmlib",
		},
	},

	{
		kind = "optee",
		name = "OP-TEE OS",

		files = { "Makefile", },

		dirs = {
			"core", "ta", "ldelf", "mk",
		},
	},

	{
		kind = "buildroot",
		name = "Buildroot",

		files = { "Makefile", "Config.in", },

		dirs = {
			"package", "toolchain", "fs", "system",
		},
	},

	{
		kind = "qemu",
		name = "QEMU",

		files = { "meson.build", "qemu-options.hx", },

		dirs = {
			"include/qemu", "target",
		},
	},
}

-- Check that a marker exists and has the expected type
local function has_marker(root, marker, expected_type)
	local path = vim.fs.joinpath(root, marker)
	local stat = vim.uv.fs_stat(path)

	return stat ~= nil and stat.type == expected_type
end

-- Check whether a directory matches a project signature
local function matches_signature(root, signature)
	for _, file in ipairs(signature.files or {}) do
		if not has_marker(root, file, "file") then
			return false
		end
	end

	for _, dir in ipairs(signature.dirs or {}) do
		if not has_marker(root, dir, "directory") then
			return false
		end
	end

	return true
end

-- Classify a single directory
function M.classify(root)
	for _, signature in ipairs(signatures) do
		if matches_signature(root, signature) then
			return {
				kind = signature.kind,
				name = signature.name,
				root = root,
			}
		end
	end

	return nil
end

-- A .git marker can be a directory or a file
-- Files are used by Git worktrees and submodules
local function has_git_marker(root)
	local stat = vim.uv.fs_stat(
		vim.fs.joinpath(root, ".git")
	)

	return stat ~= nil and (stat.type == "directory" or stat.type == "file")

end

-- Discover the source project and nearest Git root candidate
-- associated with an absolute source filename
function M.discover(filename)
	local result = {}

	if not filename or filename == "" then
		return result
	end

	for dir in vim.fs.parents(filename) do
		-- Keep the closest matching source project
		if not result.project then
			result.project = M.classify(dir)
		end

		-- Do not classigy an unrelated outer repo as current source project
		if has_git_marker(dir) then
			result.git_root_candidate = dir
			break
		end
	end

	return result
end

return M

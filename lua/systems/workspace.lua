local M = {}

local uv = vim.uv

local MANIFEST_NAME = ".nvim-systems.json"
local SCHEMA_VERSION = 1

-- Workspace manifests are small configuration documents, hence this size
local MAX_MANIFEST_SIZE = 1024 * 1024

-- Validate the support workspace manifest schema.
local function validate_manifest(data)
	if type(data) ~= "table" or vim.islist(data) then
		return nil, "Workspace manifest must be a JSON object"
	end

	if data.version ~= SCHEMA_VERSION then
		return nil, "Unsupported workspace manifest version: "
		    .. tostring(data.version)
	end

	if type(data.name) ~= "string"
	    or not data.name:match("%S") then
		return nil, "Workspace name must be a non-empty string"
	end

	return true
end

-- Read a manifest without executing project-priveleged code.
local function read_manifest(path)
	local stat, stat_err = uv.fs_lstat(path)

	if not stat then
		return nil, tostring(stat_err)
	end

	if stat.type ~= "file" then
		return nil, "Workspace manifest must be a regular file"
	end

	if stat.size > MAX_MANIFEST_SIZE then
		return nil, "Workspace manifest exceeds the size limit"
	end

	local fd, open_err = uv.fs_open(path, "r", 0)

	if not fd then
		return nil, tostring(open_err)
	end

	local contents, read_err = uv.fs_read(fd, MAX_MANIFEST_SIZE + 1, 0)

	local closed, close_err = uv.fs_close(fd)

	if not contents then
		return nil, tostring(read_err)
	end

	if not closed then
		return nil, tostring(close_err)
	end

	if #contents > MAX_MANIFEST_SIZE then
		return nil, "Workspace manifest exceeds the size limit"
	end

	local ok, data = pcall(vim.json.decode, contents)

	if not ok then
		return nil, "Invalid workspace JSON: " .. tostring(data)
	end

	local valid, validation_err = validate_manifest(data)

	if not valid then
		return nil, validation_err
	end

	return data
end

-- Local a workspace from an explicit root directory
function M.load(root)
	if type(root) ~= "string" or root == "" then
		return nil, "A workspace directory is required"
	end

	root = vim.fs.abspath(root)

	local path = vim.fs.joinpath(root, MANIFEST_NAME)

	local data, err = read_manifest(path)

	if not data then
		return nil, path .. ": " .. tostring(err)
	end

	return {
		name = data.name,
		root = root,
		manifest = path,
		version = data.version,
	}
end

-- find the nearest enclosing workspace.
--
-- Workspace discovery deliberately crosses Git boundaries, as a single
-- workspace can contain multiple independent git repositories
function M.discover(filename)
	if type(filename) ~= "string" or filename == "" then
		return nil
	end

	filename = vim.fs.abspath(filename)

	for dir in vim.fs.parents(filename) do
		local path = vim.fs.joinpath(dir, MANIFEST_NAME)

		local stat, err, code = uv.fs_lstat(path)

		if stat then
			return M.load(dir)
		end

		if code ~= "ENOENT" and code ~= "ENOTDIR" then
			return nil, path .. ": " .. tostring(err)
		end
	end

	-- An unregistered project is a valid condition.
	return nil
end

function M.register(root)
	if type(root) ~= "string" or root == "" then
		return nil, "A workspace directory is required"
	end

	root = vim.fs.abspath(root)

	local resolved, resolve_err = uv.fs_realpath(root)
	if not resolved then
		return nil, tostring(resolve_err)
	end

	root = resolved

	local stat = uv.fs_stat(root)

	if not stat or stat.type ~= "directory" then
		return nil, "Workspace root must be an existing directory"
	end

	local path = vim.fs.joinpath(root, MANIFEST_NAME)

	local data = {
		version = SCHEMA_VERSION,
		name = vim.fs.basename(root),
	}

	local valid, validation_err = validate_manifest(data)

	if not valid then
		return nil, validation_err
	end

	local contents = vim.json.encode(data) .. "\n"

	-- exclusive creation prevents accidental overwrites
	local fd, open_err, code = uv.fs_open(path, "wx", tonumber("644", 8))

	if not fd then
		if code == "EEXIST" then
			return nil, "Workspace manifest already exists: " .. path
		end

		return nil, tostring(open_err)
	end

	local written, write_err = uv.fs_write(fd, contents, 0)

	local closed, close_err = uv.fs_close(fd)

	if written ~= #contents then
		return nil, "Incomplete workspace manifest: "
		.. path
		.. " ("
		.. tostring(write_err or "short write")
		.. ")"
	end

	if not closed then
		return nil, tostring(close_err)
	end

	return M.load(root)
end

return M

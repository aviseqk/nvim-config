-- This module is responsible for the local profile state persistence on the disk

local M = {}

local uv = vim.uv
local MAX_SIZE = 4096

-- one independent state file per canonical root and project ID
function M.path(workspace, project_id, state_root)
	local root, err = uv.fs_realpath(workspace.root)

	if not root then
		return nil, tostring(err)
	end

	state_root = state_root
	    or vim.fs.joinpath(vim.fn.stdpath("state"), "systems", "profiles")

	return vim.fs.joinpath(
		state_root,
		vim.fn.sha256(root),
		vim.fn.sha256(project_id) .. ".json"
	)
end

-- read a saved profile selection
function M.read(workspace, project_id, state_root)
	local path, err = M.path(workspace, project_id, state_root)

	if not path then
		return nil, err
	end

	local stat, stat_err, code = uv.fs_lstat(path)

	if not stat then
		if code == "ENOENT" then
			return nil
		end

		return nil, tostring(stat_err)
	end

	if stat.type ~= "file" or stat.size > MAX_SIZE then
		return nil, "Invalid profile state file: " .. path
	end

	local fd, open_err = uv.fs_open(path, "r", 0)

	if not fd then
		return nil, tostring(open_err)
	end

	local contents, read_err = uv.fs_read(fd, MAX_SIZE + 1, 0)
	local closed, close_err = uv.fs_close(fd)

	if not contents then
		return nil, tostring(read_err)
	end

	if not closed then
		return nil, tostring(close_err)
	end

	if #contents > MAX_SIZE then
		return nil, "Profile state exceeds size limit"
	end

	local ok, data = pcall(vim.json.decode, contents)

	if not ok
	    or type(data) ~= "table"
	    or vim.islist(data)
	    or data.version ~= 1
	    or type(data.profile) ~= "string"
	    or #data.profile > 128
	    or not data.profile:match("^[%w_.-]+$") then
		return nil, "Invalid profile selection state: " .. path
	end

	return data.profile
end

-- persist an explicit profile selection
function M.write(workspace, project_id, profile_id, state_root)
	if type(profile_id) ~= "string"
	    or #profile_id > 128
	    or not profile_id:match("^[%w_.-]+$") then
		return nil, "Invalid profile ID"
	end

	local path, err = M.path(workspace, project_id, state_root)

	if not path then
		return nil, err
	end

	local dir = vim.fs.dirname(path)

	local ok, mkdir_err = pcall(vim.fn.mkdir, dir, "p", 448)

	if not ok then
		return nil, tostring(mkdir_err)
	end

	local data = vim.json.encode({
		version = 1,
		profile = profile_id,
	}) .. "\n"

	-- write beside the final file, then atomically replace it
	local fd, temp_or_err = uv.fs_mkstemp(
		vim.fs.joinpath(dir, ".selection-XXXXXX")
	)

	if not fd then
		return nil, tostring(temp_or_err)
	end

	local temp = temp_or_err

	local written, write_err = uv.fs_write(fd, data, 0)
	local closed, close_err = uv.fs_close(fd)

	if written ~= #data or not closed then
		uv.fs_unlink(temp)

		return nil, tostring(write_err or close_err or "short write")
	end

	local renamed, rename_err = uv.fs_rename(temp, path)

	if not renamed then
		uv.fs_unlink(temp)
		return nil, tostring(rename_err)
	end

	return true
end

-- Remove a saved selection without modifying the workspace manifest.
function M.clear(workspace, project_id, state_root)
	local path, err = M.path(
		workspace, project_id, state_root
	)

	if not path then
		return nil, err
	end

	local ok, unlink_err, code = uv.fs_unlink(path)

	if not ok and code ~= "ENOENT" then
		return nil, tostring(unlink_err)
	end

	return true
end

return M

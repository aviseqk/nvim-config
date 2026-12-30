local M = {}

local uv = vim.uv
local project = require("systems.project")

local MAX_DEPTH = 2
local MAX_DIRS = 512
local MARKER = ".nvim-systems.json"

local ignored = {
	out = true,
	build = true,
	node_modules = true,
	venv = true,
	__pycache__ = true,
}

local function join(root, path)
	return path == "." and root or vim.fs.joinpath(root, path)
end

local function contains(root, path)
	return path == root
	    or vim.startswith(
		    path,
		    root == "/" and "/" or root .. "/"
	    )
end

-- The caller supplies a workspace returned by
-- systems.workspace.load() or systems.workspace.discover().
function M.list(workspace)
	local root, err = uv.fs_realpath(workspace.root)

	if not root then
		return nil, tostring(err)
	end

	local entries, by_path, by_id = {}, {}, {}

	local function add(relative, declared, detected)
		local absolute = join(root, relative)
		local id = declared and declared.id or relative

		if by_id[id] then
			return nil, "Duplicate project ID: " .. id
		end

		local entry = {
			id = id,
			path = relative,
			root = absolute,

			kind = (declared and declared.kind)
			    or (detected and detected.kind)
			    or "generic",

			name = (declared and declared.name)
			    or (detected and detected.name)
			    or vim.fs.basename(absolute),

			origin = declared and "declared" or "discovered",
		}

		entries[#entries + 1] = entry

		by_path[relative] = entry
		by_id[id] = entry

		return true
	end

	-- Phase 1: resolve explicitly declared projects.
	for _, declaration in ipairs(workspace.projects or {}) do
		local absolute = join(root, declaration.path)
		local resolved = uv.fs_realpath(absolute)
		local stat = resolved and uv.fs_stat(resolved)

		if not stat or stat.type ~= "directory" then
			return nil,
			    "Declared project directory is missing or invalid: "
			    .. absolute
		end

		-- Reject aliases and paths escaping the canonical workspace root.
		if resolved ~= absolute or not contains(root, resolved) then
			return nil,
			    "Declared project path resolves through a symlink: "
			    .. absolute
		end

		-- Explicit declarations cannot claim another engineering workspace.
		local dir = absolute

		while dir ~= root do
			if uv.fs_lstat(vim.fs.joinpath(dir, MARKER)) then
				return nil,
				    "Declared project belongs to a nested workspace: "
				    .. dir
			end

			dir = vim.fs.dirname(dir)
		end

		local ok, add_err = add(
			declaration.path,
			declaration,
			project.classify(absolute)
		)

		if not ok then
			return nil, add_err
		end
	end

	-- Phase 2: bounded automatic project discovery.
	local visited = 0

	local function scan(relative, depth)
		visited = visited + 1

		if visited > MAX_DIRS then
			return nil,
			    "Workspace discovery exceeds "
			    .. MAX_DIRS
			    .. " directories"
		end

		local dir = join(root, relative)

		if depth > 0
		    and uv.fs_lstat(vim.fs.joinpath(dir, MARKER)) then
			return true
		end

		-- Do not descend into project internals.
		if by_path[relative] then
			return true
		end

		local detected = project.classify(dir)

		if detected then
			return add(relative, nil, detected)
		end

		if depth == MAX_DEPTH then
			return true
		end

		local handle, scan_err = uv.fs_scandir(dir)

		if not handle then
			return nil, tostring(scan_err)
		end

		while true do
			local name = uv.fs_scandir_next(handle)

			if not name then
				break
			end

			if name:sub(1, 1) ~= "." and not ignored[name] then
				local stat = uv.fs_lstat(
					vim.fs.joinpath(dir, name)
				)

				-- No filesystem traversal through symbolic links.
				if stat and stat.type == "directory" then
					local child = relative == "."
					    and name
					    or relative .. "/" .. name

					local ok, child_err = scan(child, depth + 1)

					if not ok then
						return nil, child_err
					end
				end
			end
		end

		return true
	end

	if workspace.auto_discover ~= false then
		local ok, scan_err = scan(".", 0)

		if not ok then
			return nil, scan_err
		end
	end

	-- Stable ordering independent of filesystem enumeration order.
	table.sort(entries, function(a, b)
		return a.id < b.id
	end)

	return entries
end

-- Find the most specific owning project in an already resolved inventory.
function M.find(entries, filename)
	if type(filename) ~= "string" or filename == "" then
		return nil
	end

	local absolute = vim.fs.abspath(filename)

	local path = uv.fs_realpath(absolute)
	    or vim.fs.normalize(absolute, { plain = true })

	local best

	for _, entry in ipairs(entries) do
		if contains(entry.root, path)
		    and (not best or #entry.root > #best.root) then
			best = entry
		end
	end

	return best
end

-- Inspect a workspace inventory from a source buffer
-- or from an explicitly supplied workspace root.
function M.inspect(root)
	local workspace_module = require("systems.workspace")
	local ctx = require("systems.context").get(0)

	local workspace, err

	if root then
		workspace, err = workspace_module.load(root)
	else
		if ctx then
			workspace = ctx.workspace
			err = ctx.workspace_error
		else
			-- Discover from the window's cwd when no source buffer is active.
			workspace, err = workspace_module.discover(
				vim.fs.joinpath(vim.fn.getcwd(), MARKER)
			)
		end
	end

	if not workspace then
		vim.notify(
			err or "No registered systems workspace",
			vim.log.levels.WARN
		)

		return
	end

	local entries, inventory_error = M.list(workspace)

	if not entries then
		vim.notify(inventory_error, vim.log.levels.ERROR)
		return
	end

	vim.print({
		workspace = workspace.name,
		root = workspace.root,

		active_project = ctx
		    and M.find(entries, ctx.file)
		    or nil,

		projects = entries,
	})
end

return M

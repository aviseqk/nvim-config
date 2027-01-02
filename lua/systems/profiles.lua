-- This module contains the build profile resolution and selection logic

local M = {}

local uv = vim.uv
local inventory = require("systems.inventory")
local state = require("systems.profile_state")


-- Resolve declarative profiles against the actual project inventory
function M.list(workspace, projects)
	local by_id = {}

	for _, project in ipairs(projects) do
		by_id[project.id] = project
	end

	local entries = {}

	for _, declaration in ipairs(workspace.profiles or {}) do
		local project = by_id[declaration.project]

		if not project then
			return nil,
			    "Profile " .. declaration.id
			    .. " refers to an unknown project: "
			    .. declaration.project
		end

		local absolute = vim.fs.abspath(
			declaration.build_dir,
			{
				cwd = workspace.root,
			}
		)

		local build_dir = uv.fs_realpath(absolute)
		    or vim.fs.normalize(absolute, { plain = true })

		local stat, stat_err, code = uv.fs_stat(build_dir)

		if not stat and code ~= "ENOENT" then
			return nil,
			    "Cannot inspect build directory: "
			    .. build_dir .. ": " .. tostring(stat_err)
		end

		if stat and stat.type ~= "directory" then
			return nil,
			    "Build path is not a directory: " .. build_dir
		end

		entries[#entries + 1] = {
			id = declaration.id,
			name = declaration.name or declaration.id,

			project_id = project.id,
			project_root = project.root,

			build_dir = build_dir,
			build_exists = stat ~= nil,

			default = declaration.default == true,
		}
	end

	table.sort(entries, function(a, b)
		if a.project_id == b.project_id then
			return a.id < b.id
		end

		return a.project_id < b.project_id
	end)

	return entries
end

-- Extract profiles belonging to a specific project
function M.for_project(entries, project_id)
	local result = {}

	for _, entry in ipairs(entries) do
		if entry.project_id == project_id then
			result[#result + 1] = entry
		end
	end

	return result
end

local function find(entries, project_id, profile_id)
	for _, entry in ipairs(entries) do
		if entry.project_id == project_id
		    and entry.id == profile_id then
			return entry
		end
	end
end

-- Returns:
-- active profile, selection source, optional error.
function M.active(workspace, entries, project_id, state_root)
	local saved, err = state.read(workspace, project_id, state_root)

	if err then
		return nil, "state_error", err
	end

	if saved then
		local entry = find(entries, project_id, saved)

		if not entry then
			return nil, "stale",
			    "Saved profile no longer exists: " .. saved
		end

		return entry, "saved"
	end

	local candidates = M.for_project(entries, project_id)

	for _, entry in ipairs(candidates) do
		if entry.default then
			return entry, "default"
		end
	end

	if #candidates == 1 then
		return candidates[1], "single"
	end

	return nil, #candidates == 0 and "none" or "unselected"
end

-- Select and persist an existing profile
function M.select(workspace, entries, project_id, profile_id, state_root)
	local entry = find(entries, project_id, profile_id)

	if not entry then
		return nil, "Unknown profile for "
		    .. project_id .. ": " .. profile_id
	end

	local ok, err = state.write(
		workspace, project_id, profile_id, state_root
	)

	if not ok then
		return nil, err
	end

	return entry
end

-- Resolve inventory and profiles for a source buffer on demand.
local function current()
	local ctx, err = require("systems.context").get(0)

	if not ctx then
		return nil, err
	end

	if not ctx.workspace then
		return nil,
		    ctx.workspace_error
		    or "No registered systems workspace"
	end

	local projects, inventory_error = inventory.list(ctx.workspace)

	if not projects then
		return nil, inventory_error
	end

	local project = inventory.find(projects, ctx.file)

	if not project then
		return nil,
		    "Current file does not belong to an inventoried project"
	end

	local entries, profile_err = M.list(ctx.workspace, projects)

	if not entries then
		return nil, profile_err
	end

	return {
		workspace = ctx.workspace,
		project = project,
		profiles = entries,
	}
end

local function notify_error(err)
	vim.notify(err, vim.log.levels.ERROR)
end

-- Inspect build profiles belonging to the current project
function M.inspect()
	local ctx, err = current()

	if not ctx then
		return notify_error(err)
	end

	local active, source, active_err = M.active(
		ctx.workspace, ctx.profiles, ctx.project.id
	)

	vim.print({
		workspace = ctx.workspace.name,
		project = ctx.project.id,

		profiles = M.for_project(ctx.profiles, ctx.project.id),

		active_profile = active,
		selection = source,
		selection_error = active_err,

	})
end

-- Notify interested subsystems after a successful change to the persisted build profile.
local function profile_changed(workspace, project)
	vim.api.nvim_exec_autocmds("User", {
		pattern = "SystemsProfileChanged",
		modeline = false,

		data = {
			workspace = {
				root = workspace.root,
			},

			project = {
				id = project.id,
			},
		},
	})
end

-- Select through a native picker, or directly by profile ID.
function M.select_current(id)
	local ctx, err = current()

	if not ctx then
		return notify_error(err)
	end

	local function choose(profile_id)
		-- The picker may complete later.
		-- Reload the original workspace, not the current buffer's workspace.
		local workspace, load_err =
		    require("systems.workspace").load(ctx.workspace.root)

		if not workspace then
			return notify_error(load_err)
		end

		local projects, inventory_error = inventory.list(workspace)

		if not projects then
			return notify_error(inventory_error)
		end

		local entries, profiles_err = M.list(
			workspace, projects
		)

		if not entries then
			return notify_error(profiles_err)
		end

		local selected, select_err = M.select(
			workspace,
			entries,
			ctx.project.id,
			profile_id
		)

		if not selected then
			return notify_error(select_err)
		end

		vim.notify(
			"Active build profile: "
			.. ctx.project.id
			.. "/"
			.. selected.id
		)

		profile_changed(workspace, ctx.project)
	end

	if id then
		return choose(id)
	end

	local candidates = M.for_project(
		ctx.profiles,
		ctx.project.id
	)

	if #candidates == 0 then
		return vim.notify(
			"No build profiles for " .. ctx.project.id,
			vim.log.levels.WARN
		)
	end

	vim.ui.select(
		candidates,
		{
			prompt = "Build profile for " .. ctx.project.id,

			format_item = function(entry)
				return entry.id
				    .. " — "
				    .. entry.name
				    .. " — "
				    .. entry.build_dir
			end,
		},
		function(entry)
			if entry then
				choose(entry.id)
			end
		end
	)
end

-- Return to automatic/default selection
function M.reset_current()
	local ctx, err = current()

	if not ctx then
		return notify_error(err)
	end

	local ok, clear_err = state.clear(ctx.workspace, ctx.project.id)

	if not ok then
		return notify_error(clear_err)
	end

	vim.notify("Cleared saved build profile for " .. ctx.project.id)

	profile_changed(ctx.workspace, ctx.project)
end

return M

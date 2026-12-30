local M = {}

local project = require("systems.project")
local workspace = require("systems.workspace")

-- Collect the currently attached language servers
local function get_lsp_clients(bufnr)
	local clients = {}

	for _, client in ipairs(vim.lsp.get_clients({
		bufnr = bufnr,
	})) do
		clients[#clients + 1] = {
			id = client.id,
			name = client.name,
			root = client.root_dir,
		}
	end

	return clients
end

-- Collect the development context for a source buffer
function M.get(bufnr)
	if bufnr == nil or bufnr == 0 then
		bufnr = vim.api.nvim_get_current_buf()
	end

	if not vim.api.nvim_buf_is_valid(bufnr) then
		return nil, "Invalid buffer"
	end

	-- Ignore terminals, quickfix, help, scratch buffers, etc
	if vim.bo[bufnr].buftype ~= "" then
		return nil, "Not a regular file buffer"
	end

	local filename = vim.api.nvim_buf_get_name(bufnr)

	if filename == "" then
		return nil, "Buffer has no associated filename"
	end

	local discovery = project.discover(filename)

	local current_workspace, workspace_err = workspace.discover(filename)

	return {
		bufnr = bufnr,
		file = filename,
		filetype = vim.bo[bufnr].filetype,

		workspace = current_workspace,
		workspace_error = workspace_err,

		project = discovery.project,

		git_root_candidate = discovery.git_root_candidate,

		lsp = get_lsp_clients(bufnr),
	}
end

-- Resolve the engineering context on demand, also to keep M.get() lightweight
function M.resolve(bufnr)
	local ctx, err = M.get(bufnr)

	if not ctx then
		return nil, err
	end

	if not ctx.workspace then
		return ctx
	end

	local inventory = require("systems.inventory")
	local profiles = require("systems.profiles")

	local projects, inventory_error = inventory.list(ctx.workspace)

	if not projects then
		ctx.inventory_error = inventory_error
		return ctx
	end

	local resolved = inventory.find(projects, ctx.file)

	if not resolved then
		return ctx
	end

	ctx.project = resolved

	local entries, profiles_err = profiles.list(ctx.workspace, projects)

	if not entries then
		ctx.profile_error = profiles_err
		return ctx
	end

	ctx.active_profile,
	ctx.profile_selection,
	ctx.profile_error = profiles.active(
		ctx.workspace, entries, resolved.id
	)

	return ctx
end

-- Inspect the cntext from the current editor window
function M.inspect()
	local context, err = M.resolve(0)

	if not context then
		vim.notify(
			err or "Could not determine systems context",
			vim.log.levels.INFO
		)

		return
	end

	-- The working directory belongs to the current window
	context.cwd = vim.fn.getcwd()

	vim.print(context)
end

return M

-- This module right now identifies the active project, profile,
-- resolves its build directory, locates its compilation database in source dir,
-- compares the resolved filesystem paths, inspects the linux kernel config
-- when applicable, and report the architecture and compiler information recorded
-- in the kernel configuration and so
-- TODO: its responsibilities may change later

local M = {}

-- inspect build metadata without modifying the build environment
function M.inspect()
	local ctx, err = require("systems.context").resolve(0)

	local p = ctx and ctx.active_profile

	if not p then
		local reason = err
			or (ctx and (
			ctx.workspace_error
			or ctx.inventory_error
			or ctx.profile_error
			or ctx.profile_selection
			))
			or "no active profile"

		return vim.notify(
			"SystemsTarget: " .. reason,
			vim.log.levels.WARN
		)
	end

	-- locate a compilation database and resolve symbolic links
	local function database(dir)
		local path = vim.fs.joinpath(dir, "compile_commands.json")

		local stat = vim.uv.fs_stat(path)

		if stat and stat.type == "file" then
			return vim.uv.fs_realpath(path) or path
		end
	end

	local build = database(p.build_dir)
	local source = database(p.project_root)

	local report = {
		project = p.project_id,
		profile = p.id,
		build_dir = p.build_dir,

		build_database = build or "not found",
		source_database = source or "not found",
	}

	if build and source then
		report.database_paths = build == source and "same" or "different"
	end

	-- linux-specific build configuration inspection
	if ctx.project.kind == "linux" then
		local config = require(
			"systems.linux.metadata"
		).config(p.build_dir)

		report = vim.tbl_extend("force", report, config)
	end

	vim.print(report)
end

return M

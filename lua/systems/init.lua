local M = {}

function M.setup()
	require("systems.artifacts").setup()

	vim.api.nvim_create_user_command(
		"SystemsContext",
		function()
			require("systems.context").inspect()
		end,
		{
			desc = "Inspect systems development context",
		}
	)

	vim.api.nvim_create_user_command(
		"SystemsWorkspaceInit",
		function(opts)
			local workspace, err =
			    require("systems.workspace").register(opts.fargs[1])

			if not workspace then
				vim.notify(err or "Workspace registration failed", vim.log.levels.ERROR)

				return
			end

			vim.notify("Initialized systems workspace: " .. workspace.name, vim.log.levels.INFO)
		end,
		{
			nargs = 1,
			complete = "dir",
			desc = "Initialize a systems workspace",
		}
	)

	vim.api.nvim_create_user_command(
		"SystemsProjects",
		function(opts)
			require("systems.inventory").inspect(opts.fargs[1])
		end,
		{
			nargs = "?",
			complete = "dir",
			desc = "Inspect the systems workspace project inventory",
		}
	)

	vim.api.nvim_create_user_command(
		"SystemsProfiles",
		function()
			require("systems.profiles").inspect()
		end,
		{
			desc = "Inspect build profiles for the current project"
		}
	)

	vim.api.nvim_create_user_command(
		"SystemsProfileSelect",
		function(opts)
			require("systems.profiles").select_current(opts.fargs[1])
		end,
		{
			nargs = "?",
			desc = "Select the current project's active build profile",
		}
	)

	vim.api.nvim_create_user_command(
		"SystemsProfileReset",
		function()
			require("systems.profiles").reset_current()
		end,
		{
			desc = "Clear the current project's saved profile selection",
		}
	)

	vim.api.nvim_create_user_command(
		"SystemsTarget",
		function()
			require("systems.target").inspect()
		end,
		{
			desc = "Inspect active build target and configuration metadata",
		}
	)

	-- Linux Kernel in-editor source and build inspection
	vim.api.nvim_create_user_command(
		"LinuxContext",
		function()
			require("systems.linux").open()
		end,
		{
			desc = "Inspect Linux source and selected build",
		}
	)
end

return M

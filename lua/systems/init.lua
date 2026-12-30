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
end

return M

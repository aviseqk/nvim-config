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

	-- Linux Kernel in-editor Config inspection
	vim.api.nvim_create_user_command(
		"LinuxConfig",
		function(opts)
			local name = opts.args

			if name == "" then
				local ok, word = pcall(vim.fn.expand, "<cword>")

				name = ok
				    and word:match("^CONFIG_[%w_]+$")
				    or nil
			end

			if name and not name:match("^CONFIG_[%w_]+$") then
				return vim.notify(
					"Expected CONFIG_<symbol>", vim.log.levels.WARN
				)
			end

			require("systems.linux.ui").open("C", name)
		end,
		{
			nargs = "?",
			desc = "Inspect selected kernel .config",
		}
	)

	-- Linux Kernel in-editor Config Comparison inspection (separate window, independent of active profile)
	vim.api.nvim_create_user_command(
		"LinuxConfigDiff",
		function(opts)
			require("systems.linux.compare").run(opts.fargs)
		end,
		{
			nargs = "*",
			desc = "Compare two Linux build profiles , configurations or build directories",
		}
	)

	-- Show selected build profile's config value at the cursor
	vim.api.nvim_create_user_command(
		"LinuxConfigPeek",
		function(opts)
			require("systems.linux.kconfig").peek(opts.args)
		end,
		{
			nargs = "?",
			desc = "Show selected build's config value at cursor",
		}
	)

	vim.keymap.set("n", "<leader>lp", "<cmd>LinuxConfigPeek<CR>", {
		silent = true,
		desc = "Linux: Peek configuration value",
	})

	-- Kconfig and Kbuild based basic in-editor inspection
	for _, cmd in ipairs({
		"LinuxKconfig",
		"LinuxKbuild",
	}) do
		vim.api.nvim_create_user_command(
			cmd,
			function(opts)
				require("systems.linux.kconfig").command(
					opts.args,
					cmd == "LinuxKbuild"
				)
			end,
			{
				nargs = "?",
				desc = "Find " .. cmd .. " entries in current source",
			}
		)
	end
end

return M

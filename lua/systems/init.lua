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
end

return M

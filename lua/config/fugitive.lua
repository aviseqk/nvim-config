-- Show Git history for a selected range of source lines
local function git_line_history(opts)
	if vim.bo.buftype ~= ""
		or vim.api.nvim_buf_get_name(0) == ""
	then
		vim.notify(
			"Git line history requires a file buffer",
			vim.log.levels.WARN
		)
		return
	end

	vim.cmd(string.format(
		"vertical Git log --oneline --no-patch -L%d,%d:%%",
		opts.line1, opts.line2
	))
end

-- Expose the functionality as a range-aware user command
vim.api.nvim_create_user_command("GitLineHistory", git_line_history, {
	range = true,
	desc = "Show Git history for a range of source lines",
})

-- Show Git history for the current Visual selection
vim.keymap.set("x", "<leader>gl", ":GitLineHistory<CR>", {
	silent = true,
	desc = "Git: History of selected lines",
})

vim.keymap.set("n", "<leader>gB", "<cmd>Git blame<CR>", {
	silent = true,
	desc = "Git: Open blame",
})

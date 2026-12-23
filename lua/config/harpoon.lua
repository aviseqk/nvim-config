local harpoon = require("harpoon")

harpoon:setup({
	settings = {
		save_on_toggle = true,
		sync_on_ui_close = true,
	},
})

local function my_harpoon_add_file()
	harpoon:list():add()

	local f = vim.api.nvim_buf_get_name(0)
	vim.notify("Harpoon: <" .. f .. "> added", vim.log.levels.INFO, {})
end

local toggle_opts = {
	border = { "╭", "─", "╮", "│", "╯", "─", "╰", "│" },
	ui_width_ratio = 0.375,
	title_pos = "center",
}

local function toggle_next_buffer()
	if harpoon:list():length() == 0 then
		vim.cmd("bnext")
	else
		harpoon:list():next({ui_nav_wrap = true})
	end
end

local function toggle_prev_buffer()
	if harpoon:list():length() == 0 then
		vim.cmd("bprevious")
	else
		harpoon:list():prev({ui_nav_wrap = true})
	end
end

vim.keymap.set("n", "m", my_harpoon_add_file, {
	desc = "Harpoon: Add current file",
})

vim.keymap.set("n", "MM", function()
	harpoon.ui:toggle_quick_menu(harpoon:list(), toggle_opts)
end, {
	desc = "Harpoon: Open menu",
})

for i = 1, 5 do
	vim.keymap.set("n", "M" .. i, function()
		harpoon:list():select(i)
	end, {
		desc = "Harpoon: Select file " .. i,
	})
end

-- switch buffer
vim.keymap.set("n", "<leader>hn", toggle_next_buffer, {
	desc = "Harpoon: Next file",
})

vim.keymap.set("n", "<leader>hp",toggle_prev_buffer, {
	desc = "Harpoon: Previous file",
})

local default_colorscheme = "kanagawa"

-- Choose a colorscheme with live preview
vim.keymap.set("n", "fc", "<cmd>Telescope colorscheme enable_preview=true<CR>", {
	silent = true,
	desc = "Choose colorscheme with preview",
})

-- Apply default colorscheme at startup
vim.cmd.colorscheme(default_colorscheme)

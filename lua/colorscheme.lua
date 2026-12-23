local default_colorscheme = "kanagawa"

-- Desert-specific highlight overrides
vim.api.nvim_create_autocmd("ColorScheme", {
	group = vim.api.nvim_create_augroup("DesertHighlights", {
		clear = true,
	}),

	pattern = "desert",
	desc = "Make Desert end-of-buffer background uniform",

	callback = function()
		vim.api.nvim_set_hl(0, "EndOfBuffer", {
			fg = "#6dceeb",
			bg = "bg",
			ctermfg = 81,
			ctermbg = 236,
		})
	end,
})

-- Choose a colorscheme with live preview
vim.keymap.set("n", "fc", "<cmd>Telescope colorscheme enable_preview=true<CR>", {
	silent = true,
	desc = "Choose colorscheme with preview",
})

-- Apply default colorscheme at startup
vim.cmd.colorscheme(default_colorscheme)

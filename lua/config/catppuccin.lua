local black_background = {
	base = "#000000",
	mantle = "#000000",
	crust = "#000000",
}

local function dark_highlights()
	return {
		Function = {
			fg = "#84a0c6",
			style = {},
		},
	}
end

require("catppuccin").setup({
	flavour = "mocha",

	term_colors = true,
	transparent_background = false,

	styles = {
		comments = {},
		conditionals = {},
		loops = {},
		functions = {},
		keywords = {},
		strings = {},
		variables = {},
		numbers = {},
		booleans = {},
		properties = {},
		types = {},
	},

	color_overrides = {
		mocha = vim.deepcopy(black_background),
		frappe = vim.deepcopy(black_background),
		macchiato = vim.deepcopy(black_background),
	},

	highlight_overrides = {
		mocha = dark_highlights,
		frappe = dark_highlights,
		macchiato = dark_highlights,
	},
})

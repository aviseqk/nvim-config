require("todo-comments").setup({
	signs = true,

	gui_style = {
		fg = "NONE",
		bg = "BOLD",
	},

	highlight = {
		before = "",
		keyword = "wide",
		after = "",
	},

	colors = {
		error = "#f7768e",
		warning = "#e0af68",
		info = "#7aa2f7",
		hint = "#9ece6a",
		default = "#bb9af7",
		test = "#ff9e64",
	},
})

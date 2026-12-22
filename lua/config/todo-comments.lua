require("todo-comments").setup({
	-- not using signcolumn for this, rather use it for important diagnostics, and other signs
	signs = false,

	gui_style = {
		fg = "NONE",
		bg = "BOLD",
	},

	highlight = {
		before = "",
		keyword = "wide",
		after = "",

		comments_only = true,
		multiline = false,
	},

	colors = {
		error = {
			"DiagnosticError",
			"#f7768e",
		},

		warning = {
		    "DiagnosticWarn",
		    "#e0af68",
		},

		info = {
		    "DiagnosticInfo",
		    "#7aa2f7",
		},

		hint = {
		    "DiagnosticHint",
		    "#9ece6a",
		},

		default = {
		    "Identifier",
		    "#bb9af7",
		},

		test = {
		    "#ff9e64",
		},
	},
})

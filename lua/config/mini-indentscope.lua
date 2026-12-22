local indentscope = require("mini.indentscope")

-- Disable indentation indicators in special-purpose buffers.

local excluded_filetypes = {
	dashboard = true,
	lazy = true,
	mason = true,
	notify = true,
	NvimTree = true,
	toggleterm = true,
	TelescopePrompt = true,
	TelescopeResults = true,
	Outline = true,
	fugitive = true,
	fugitiveblame = true,
	diff = true,
	help = true,
	checkhealth = true,
	qf = true,
}

local group = vim.api.nvim_create_augroup(
	"UserMiniIndentscope",
	{ clear = true }
)

vim.api.nvim_create_autocmd({ "FileType", "BufWinEnter" }, {
	group = group,
	desc = "Disable indentation scopes in special buffers",

	callback = function(event)
		local bo = vim.bo[event.buf]

		if bo.buftype ~= "" or excluded_filetypes[bo.filetype] then
			vim.b[event.buf].miniindentscope_disable = true
		end
	end,
})

-- Configure indentation scope visualization.

indentscope.setup({
	symbol = "│",

	draw = {
		delay = 80,
		animation = indentscope.gen_animation.none(),
	},

	mappings = {
		object_scope = "ii",
		object_scope_with_border = "ai",

		-- Preserve native Vim include-search commands.
		goto_top = "",
		goto_bottom = "",
	},

	options = {
		try_as_border = true,
	},
})

-- Adapt the scope indicator to the active colorscheme.

local function set_highlights()
	vim.api.nvim_set_hl(0, "MiniIndentscopeSymbol", {
		link = "Comment",
	})
end

vim.api.nvim_create_autocmd("ColorScheme", {
	group = group,
	desc = "Apply theme-aware indentation scope highlighting",
	callback = set_highlights,
})

set_highlights()

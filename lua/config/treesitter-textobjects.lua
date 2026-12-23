-- Tree-sitter textobject configuration

require("nvim-treesitter-textobjects").setup({
	select = {
		-- Search forward for the next matching syntax object if one isn't directly under the cursor
		lookahead = true,

		include_surrounding_whitespace = false,
	},
})

local select_textobject =
	require("nvim-treesitter-textobjects.select").select_textobject

-- the textobject mappings
local mappings = {
	{ "af", "@function.outer", "Select around function" },
	{ "if", "@function.inner", "Select inside function" },

	{ "ac", "@class.outer", "Select around class" },
	{ "ic", "@class.inner", "Select inside class" },

	{ "al", "@loop.outer", "Select around loop" },
	{ "il", "@loop.inner", "Select inside loop" },

	{ "ab", "@block.outer", "Select around block" },
	{ "ib", "@block.inner", "Select inside block" },

	{ "ar", "@parameter.outer", "Select around parameter" },
	{ "ir", "@parameter.inner", "Select inside parameter" },
}

for _, mapping in ipairs(mappings) do
	local lhs = mapping[1]
	local query = mapping[2]
	local desc = mapping[3]

	vim.keymap.set({ "x", "o" }, lhs, function()
		select_textobject(query, "textobjects")
	end, {
		silent = true,
		desc = desc,
	})
end

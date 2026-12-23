vim.opt.completeopt = {
	"menu",
	"menuone",
	"noselect"
}

local cmp = require('cmp')
local luasnip = require('luasnip')

require("luasnip.loaders.from_lua").lazy_load({
	paths = {
		vim.fn.expand("~/nvim-snippet")
	},
})

-- Completion item formatting --lspkind
local lspkind = require("lspkind")
lspkind.init()

local select_opts = {behavior = cmp.SelectBehavior.Insert}

cmp.setup {
	snippet = {
		expand = function(args)
			luasnip.lsp_expand(args.body)
		end,
	},
	sources = {
		{ name = "nvim_lsp", keyword_length = 2 },
		{ name = "luasnip" },
		{ name = "path" },
		{ name = "buffer", keyword_length = 3 },
	},
	mapping = {
		-- Completion selection
		['<Up>'] = cmp.mapping.select_prev_item(select_opts),
		['<Down>'] = cmp.mapping.select_next_item(select_opts),

		-- Documentation scrolling
		['<C-B>'] = cmp.mapping.scroll_docs(-4),
		['<C-F>'] = cmp.mapping.scroll_docs(4),

		-- Close completion menu
		['<C-E>'] = cmp.mapping.abort(),

		-- Confirm completion
		['<C-Y>'] = cmp.mapping.confirm({select = true}),
		['<CR>'] = cmp.mapping.confirm({select = false}),

		-- Move backward through snippet placeholders
		['<C-J>'] = cmp.mapping(function(fallback)
			if luasnip.jumpable(-1) then
				luasnip.jump(-1)
			else
				fallback()
			end
		end, {'i', 's'}),

		-- Move forward through snippet placeholders
		['<C-L>'] = cmp.mapping(function(fallback)
			if luasnip.jumpable(1) then
				luasnip.jump(1)
			else
				fallback()
			end
		end, {'i', 's'}),

		-- Complete navigation or snippet choice navigation
		['<C-P>'] = cmp.mapping(function(fallback)
			if cmp.visible() then
				cmp.select_prev_item(select_opts)
			elseif luasnip.choice_active() then
				luasnip.change_choice(-1)
			else
				fallback()
			end
		end, {'i', 's'}),

		['<C-N>'] = cmp.mapping(function(fallback)
			if cmp.visible() then
				cmp.select_next_item(select_opts)
			elseif luasnip.choice_active() then
				luasnip.change_choice(1)
			else
				fallback()
			end
		end, {'i', 's'}),

		-- Tab: completion selection or snippet expansion/navigation
		['<Tab>'] = cmp.mapping(function(fallback)
			-- if cmp popup is visible then select next entry
			if cmp.visible() then
				cmp.select_next_item(select_opts)
			-- if it's a snippet then jump between fields
			elseif luasnip.expand_or_jumpable() then
				luasnip.expand_or_jump()
			-- otherwise fallback
			else
				fallback()
			end
		end, {'i', 's'}),

		-- Shift-Tab: reverse completion selection or snippet navigation
		['<S-Tab>'] = cmp.mapping(function(fallback)
			if cmp.visible() then
				cmp.select_prev_item(select_opts)
			elseif luasnip.jumpable(-1) then
				luasnip.jump(-1)
			else
				fallback()
			end
		end, {'i', 's'}),
	},

	experimental = {
		ghost_text = true,
	},

	window = {
		completion = cmp.config.window.bordered(),
		documentation = cmp.config.window.bordered()
	},

	formatting = {
		format = lspkind.cmp_format({
			mode = 'symbol_text',
			maxwidth = 60,
			ellipsis_char = '...',
			menu = {
				buffer = "[buf]",
				nvim_lsp = "[lsp]",
				path = "[path]",
				luasnip = "[snip]",
			},
		}),
	},
}


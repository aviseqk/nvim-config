return {
	{
		"folke/tokyonight.nvim",
		lazy = true,
		config = function() require("config.tokyonight") end,
	},
	{
		"rebelot/kanagawa.nvim",
		lazy = true,
		config = function() require("config.kanagawa") end,
	},
	{
		"catppuccin/nvim",
		name = "catppuccin",
		lazy = true,
		config = function() require("config.catppuccin") end,
	},

	{
		"mason-org/mason.nvim",
		opts = {
			ui = {
				border = "rounded",
				icons = {
					package_installed = "◍",
					package_pending = "◍",
					package_uninstalled = "◍",
				},
			},
			log_level = vim.log.levels.INFO,
			max_concurrent_installers = 4,
		},
	},

	{
		"neovim/nvim-lspconfig",
		event = { "BufReadPre", "BufNewFile" },
		dependencies = {
			"hrsh7th/cmp-nvim-lsp",
			{
				"mason-org/mason-lspconfig.nvim",
				dependencies = {
					"mason-org/mason.nvim",
				},
			},
		},
		config = function() require("config.lsp") end,
	},

	{
		"nvim-telescope/telescope.nvim",
		event = "VeryLazy",
		dependencies = {
			{ "nvim-lua/plenary.nvim" },
			{ 'nvim-telescope/telescope-fzf-native.nvim', build = 'make', },
		},
		config = function() require("config.telescope") end,
	},

	{
		"nvim-tree/nvim-tree.lua",
		cmd = {
			"NvimTreeToggle",
			"NvimTreeFindFile",
		},
		keys = {
			{
				"tt",
				"<cmd>NvimTreeToggle<CR>",
				desc = "NvimTree: Toggle file explorer",
			},
			{
				"<leader>ft",
				"<cmd>NvimTreeToggle<CR>",
				desc = "NvimTree: Toggle file tree",
			},
			{
				"<leader>fT",
				"<cmd>NvimTreeFindFile<CR>",
				desc = "NvimTree: Reveal file in tree",
			}
		},
		dependencies = {
			"nvim-tree/nvim-web-devicons", -- optional, for file icon
		},
		config = function() require("config.nvim-tree") end,
	},

	{
		"nvim-lualine/lualine.nvim",
		event = "VimEnter",
		dependencies = { "nvim-tree/nvim-web-devicons" },
		config = function() require("config.lualine") end,
	},

	-- Tree-sitter parser and query management
	{
		"nvim-treesitter/nvim-treesitter",
		lazy = false,
		build = ":TSUpdate",
		config = function()
			require("config.treesitter")
		end,
	},

	-- Syntax-aware text objects
	{
		"nvim-treesitter/nvim-treesitter-textobjects",
		branch = "main",
		dependencies = {
			"nvim-treesitter/nvim-treesitter",
		},
		keys = {
			{ "af", mode = { "x", "o" }, desc = "Select around function" },
			{ "if", mode = { "x", "o" }, desc = "Select inside function" },
			{ "ac", mode = { "x", "o" }, desc = "Select around class" },
			{ "ic", mode = { "x", "o" }, desc = "Select inside class" },
			{ "al", mode = { "x", "o" }, desc = "Select around loop" },
			{ "il", mode = { "x", "o" }, desc = "Select inside loop" },
			{ "ab", mode = { "x", "o" }, desc = "Select around block" },
			{ "ib", mode = { "x", "o" }, desc = "Select inside block" },
			{ "ar", mode = { "x", "o" }, desc = "Select around parameter" },
			{ "ir", mode = { "x", "o" }, desc = "Select inside parameter" },
		},
		config = function()
			require("config.treesitter-textobjects")
		end,
	},

	{
		"MeanderingProgrammer/render-markdown.nvim",
		ft = { "markdown" },
		dependencies = {
			"nvim-treesitter/nvim-treesitter",
			"nvim-tree/nvim-web-devicons",
		},

		opts = {
			completions = {
				lsp = {
					enabled = true,
				},
			},
		},
	},

	{
		"hrsh7th/nvim-cmp",
		version = false,
		event = "InsertEnter",
		dependencies = {
			{ "onsails/lspkind-nvim" },
			{ "hrsh7th/cmp-nvim-lsp" },
			{ "hrsh7th/cmp-buffer" },
			{ "hrsh7th/cmp-path" },
			{ "L3MON4D3/LuaSnip" },
			{ "saadparwaiz1/cmp_luasnip" },
		},
		config = function() require("config.cmp") end,
	},

	{
		"hedyhli/outline.nvim",
		cmd = { "Outline", "OutlineOpen" },
		keys = {
			{
				"ts",
				"<cmd>Outline<CR>",
				desc = "Toggle Symbol Outline"
			},
		},
		dependencies = {
			"onsails/lspkind-nvim",
		},
		opts = {
			symbols = {
				icon_source = "lspkind",
			},
		},
	},

	{
		"akinsho/nvim-toggleterm.lua",

		cmd = {
			"ToggleTerm",
			"TermExec",
			"TermNew",
			"TermSelect",
		},

		keys = {
			{
				"<C-n>",
				"<cmd>ToggleTerm<CR>",
				mode = "n",
				desc = "Toggle floating terminal"
			},
		},
		opts = {
			direction = "float",

			start_in_insert = true,
			persist_mode = true,
			close_on_exit = true,

			float_opts = {
				border = "rounded",

				width = function()
					return math.floor(vim.o.columns * 0.85)
				end,

				height = function()
					return math.floor(vim.o.lines * 0.80)
				end,
			},

			on_open = function(term)
				vim.keymap.set({ "n", "t" }, "<C-n>", function()
					term:close()
				end, {
					buffer = term.bufnr,
					silent = true,
					desc = "Hide floating terminal",
				})
			end,
		},
	},
--[[
--TODO: remove this whole block, as is now manually implemented
	{
		"ironhouzi/starlite-nvim",

		keys = {
			{
				"*",
				function()
					require("starlite").star()
				end,
				desc = "Search word forward",
			},
			{
				"#",
				function()
					require("starlite").hash()
				end,
				desc = "Search word backward",
			},
			{
				"g*",
				function()
					require("starlite").g_star()
				end,
				desc = "Search partial word forward",
			},
			{
				"g#",
				function()
					require("starlite").g_hash()
				end,
				desc = "Search partial word backward",
			},
		},
	},
]]
	{
		"folke/which-key.nvim",
		event = "VeryLazy",
		config = function() require("config.which") end,
	},

	{
		"yorickpeterse/nvim-window",
		keys = {
			{
				"<leader>w",
				function()
					require("nvim-window").pick()
				end,
				desc = "nvim-window: Select window",
			},
		},

		config = function()
			require("config.nvim-window")
		end,
	},

	{
		"tpope/vim-fugitive",

		init = function()
			vim.g.nremap = vim.tbl_extend(
				"force",
				vim.g.nremap or {},
				{
					g0 = "o",
				}
			)
		end,

		config = function()
			require("config.fugitive")
		end,
	},

	{
		"natecraddock/workspaces.nvim",
		config = function() require("config.workspaces") end,
	},

	-- Preview literal color values in configuration files.
	{
		"NvChad/nvim-colorizer.lua",

		ft = {
			"lua", "css", "scss", "html", "toml", "json", "hyprlang",
		},

		cmd = {
			"ColorizerToggle", "ColorizerAttachToBuffer", "ColorizerDetachFromBuffer",
		},

		main = "colorizer",

		opts = {
			filetypes = {
				"lua", "css", "scss", "html", "toml", "json", "hyprlang",
			},

			user_default_options = {
				names = false,
				mode = "background",
			},
		},
	},
	-- Visualize and operate on indentation scopes.
	{
		"echasnovski/mini.indentscope",
		version = false,
		config = function() require("config.mini-indentscope") end,
	},

	-- Highlight and search source-code annotations.
	{
		"folke/todo-comments.nvim",

		event = {
			"BufReadPost", "BufNewFile"
		},

		cmd = {
			"TodoTelescope", "TodoQuickFix", "TodoLocList",
		},

		keys = {
			{
				"<leader>sT",
				"<cmd>TodoTelescope<CR>",
				desc = "Search TODO comments",
			},
		},

		dependencies = {
			"nvim-lua/plenary.nvim",
		},
		config = function() require("config.todo-comments") end,
	},

	{
		"ThePrimeagen/harpoon",
		branch = "harpoon2",
		dependencies = {
			"nvim-lua/plenary.nvim",
		},
		config = function() require("config.harpoon") end,
	},

	-- General notifications and LSP progress reporting
	{
		"j-hui/fidget.nvim",

		lazy = false,

		opts = {
			notification = {
				override_vim_notify = true,

				filter = vim.log.levels.INFO,
				history_size = 128,

				-- Handle notifications within Fidget itself
				redirect = function()
					return nil
				end,

				view = {
					stack_upwards = true,
					reflow = true,
				},

				window = {
					normal_hl = "NormalFloat",
					winblend = 0,
					border = "rounded",

					align = "bottom",
					h_align = "right",

					max_width = 60,
					x_padding = 1,
					y_padding = 0,
				},
			},
		},
	--	config = true,
	},
	{
		"nvimdev/dashboard-nvim",
		event = 'VimEnter',
		dependencies = { "nvim-tree/nvim-web-devicons" },
		config = function() require("config.dashboard") end,
	},
	{ "tpope/vim-sleuth" },

	{
		"jmacadie/telescope-hierarchy.nvim",
		dependencies = {
			"nvim-telescope/telescope.nvim",
		},
		keys = {
			{
				"<leader>si",
				"<cmd>Telescope hierarchy incoming_calls<cr>",
				desc = "LSP: [S]earch [I]ncoming Calls",
			},
			{
				"<leader>so",
				"<cmd>Telescope hierarchy outgoing_calls<cr>",
				desc = "LSP: [S]earch [O]utgoing Calls",
			},
		},
		config = function()
			require("telescope").load_extension("hierarchy")
		end,
	},
}

local function on_attach(bufnr)
	local api = require('nvim-tree.api')

	-- Register NvimTree's documented default mappings
	api.map.on_attach.default(bufnr)

	-- Additional mapping: close the current directory and navigate upward
	vim.keymap.set("n", "<S-CR>", api.node.navigate.parent_close, {
		buffer = bufnr,
		noremap = true,
		silent = true,
		nowait = true,
		desc = "NvimTree: Close directory",
	})

end



require("nvim-tree").setup({
	on_attach = on_attach,

	-- netrw is also disabled early in init.lua
	disable_netrw = true,

	hijack_cursor = true,

	-- Project root synchronization
	sync_root_with_cwd = true,
	respect_buf_cwd = true,

	tab = {
		sync = {
			open = true,

		        -- Dedicated artifact inspection buffers do not require a file explorer.
			ignore = {
			    "artifactinspect",
			    "artifactnav",
			    "artifactsearch",
			    "artifactsearchresults",
			    "artifactpicker",
			},
		},
	},

	-- Keep the tree aligned with currently focused file
	update_focused_file = {
		enable = true,

		update_root = {
			enable = true,
			ignore_list = {
				".git",
				"node_modules",
				".cache"
			},
		},
	},

	-- lsp diagnostics in the tree signcolumn
	diagnostics = {
		enable = true,

		icons = {
			hint = "",
			info = "",
			warning = "",
			error = ""
		},
	},

	-- Filesystem trash
	trash = {
		cmd = "trash-put",
	},

	ui = {
		confirm = {
			trash = true,
		},
	},

	actions = {
		open_file = {
			-- keep tree open when a file is opened
			resize_window = false,
			window_picker = {
				enable = true,
				chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890",
				exclude = {
					filetype = {
						"packer",
						"qf",
						"diff",
						"fugitive",
						"fugitiveblame",
					},
					buftype = { "nofile", "terminal", "help" },
				},
			},
		},
	},

	renderer = {
		-- Git status presentation
		highlight_git = "all",
		highlight_opened_files = "icon",

		root_folder_label = ":~",

		add_trailing = true,
		group_empty = true,

		icons = {
			padding = {
				icon = " ",
				folder_arrow = " ",
			},

			symlink_arrow = " >> ",

			glyphs = {
				default = "",
				symlink = "",
				git = {
					unstaged = "",
					staged = "S",
					unmerged = "",
					renamed = "➜",
					deleted = "",
					untracked = "U",
					ignored = "◌",
				},
				folder = {
					default = "",
					open = "",
					empty = "",
					empty_open = "",
					symlink = "",
				},
			},
		},

		indent_markers = {
			enable = true,
			icons = {
				corner = "└ ",
				edge = "│ ",
				none = "  ",
			},
		},
	},

	filters = {
		dotfiles = true,
		git_ignored = true,
		custom = {
			"\\.o$",
			"\\.ko$",
			"\\.a$",
			"\\.mod$",
			"^\\.git",
			"^\\.gitignore$",
			"^modules\\.order$"
		},
	},

	view = {
		-- width of the window, can be either a number (columns) or a string in `%`
		width = 30,
		-- side of the tree, can be one of 'left' | 'right' | 'top' | 'bottom'
		side = "left",
	},
})

-- TODO: delete the following
  -- Default mappings not inserted as:
  --  remove_keymaps = true
  --  OR
  --  view.mappings.custom_only = true


  -- Mappings migrated from view.mappings.list
  --
  -- You will need to insert "your code goes here" for any mappings with a custom action_cb
  --[[
  --
local function opts(desc)
	return { desc = 'nvim-tree: ' .. desc, buffer = bufnr, noremap = true, silent = true, nowait = true }
end
  vim.keymap.set('n', '<CR>', api.node.open.edit, opts('Open'))
  vim.keymap.set('n', 'o', api.node.open.edit, opts('Open'))
  vim.keymap.set('n', '<2-LeftMouse>', api.node.open.edit, opts('Open'))
  vim.keymap.set('n', '<2-RightMouse>', api.tree.change_root_to_node, opts('CD'))
  vim.keymap.set('n', '<C-]>', api.tree.change_root_to_node, opts('CD'))
  vim.keymap.set('n', '<C-v>', api.node.open.vertical, opts('Open: Vertical Split'))
  vim.keymap.set('n', '<C-x>', api.node.open.horizontal, opts('Open: Horizontal Split'))
  vim.keymap.set('n', '<C-t>', api.node.open.tab, opts('Open: New Tab'))
  vim.keymap.set('n', '<', api.node.navigate.sibling.prev, opts('Previous Sibling'))
  vim.keymap.set('n', '>', api.node.navigate.sibling.next, opts('Next Sibling'))
  vim.keymap.set('n', 'P', api.node.navigate.parent, opts('Parent Directory'))
  vim.keymap.set('n', '<BS>', api.node.navigate.parent_close, opts('Close Directory'))
  vim.keymap.set('n', '<S-CR>', api.node.navigate.parent_close, opts('Close Directory'))
  vim.keymap.set('n', '<Tab>', api.node.open.preview, opts('Open Preview'))
  vim.keymap.set('n', 'K', api.node.navigate.sibling.first, opts('First Sibling'))
  vim.keymap.set('n', 'J', api.node.navigate.sibling.last, opts('Last Sibling'))
  vim.keymap.set('n', 'H', api.tree.toggle_hidden_filter, opts('Toggle Dotfiles'))
  vim.keymap.set('n', 'R', api.tree.reload, opts('Refresh'))
  vim.keymap.set('n', 'a', api.fs.create, opts('Create'))
  vim.keymap.set('n', 'd', api.fs.remove, opts('Delete'))
  vim.keymap.set('n', 'r', api.fs.rename, opts('Rename'))
  vim.keymap.set('n', '<C-r>', api.fs.rename_sub, opts('Rename: Omit Filename'))
  vim.keymap.set('n', 'x', api.fs.cut, opts('Cut'))
  vim.keymap.set('n', 'c', api.fs.copy.node, opts('Copy'))
  vim.keymap.set('n', 'p', api.fs.paste, opts('Paste'))
  vim.keymap.set('n', 'y', api.fs.copy.filename, opts('Copy Name'))
  vim.keymap.set('n', 'Y', api.fs.copy.relative_path, opts('Copy Relative Path'))
  vim.keymap.set('n', 'gy', api.fs.copy.absolute_path, opts('Copy Absolute Path'))
  vim.keymap.set('n', '[c', api.node.navigate.git.prev, opts('Prev Git'))
  vim.keymap.set('n', ']c', api.node.navigate.git.next, opts('Next Git'))
  vim.keymap.set('n', '-', api.tree.change_root_to_parent, opts('Up'))
  vim.keymap.set('n', 's', api.node.run.system, opts('Run System'))
  vim.keymap.set('n', 'q', api.tree.close, opts('Close'))
  vim.keymap.set('n', 'g?', api.tree.toggle_help, opts('Help'))
end
]]

local telescope = require("telescope")
local actions = require("telescope.actions")
local action_set = require("telescope.actions.set")
local state = require("telescope.state")
local builtin = require("telescope.builtin")

-- resolve the git root from current buffer, fallback to current window's working directory
local function project_root()
	return vim.fs.root(0, { ".git" }) or vim.fn.getcwd()
end

-- create the tag-stack entry for the location from whcih picker was opened.
local function make_tag_item()
	return {
		tagname = vim.fn.expand("<cword>"),

		from = {
			vim.fn.bufnr("%"),
			vim.fn.line("."),
			vim.fn.col("."),
			0,
		},

		winid = vim.fn.win_getid(),
	}
end

-- Shared mappings for pickers whcih should support tag-stack navigation
local function attach_tag_navigation(tag_item)
	return function(_, map)
		map("i", "<C-g>", actions.to_fuzzy_refine)

		map({ "i", "n" }, "<CR>", function(prompt_bufnr)
			vim.fn.settagstack(
				tag_item.winid,
				{ items = { tag_item } },
				"t"
			)

			actions.select_default(prompt_bufnr)
			actions.center(prompt_bufnr)
		end)

		return true
	end
end

-- Scroll the preview or results window by one page
local function scroll_page(prompt_bufnr, direction, target)
	local status = state.get_status(prompt_bufnr)
	local picker = status.picker
	local layout = status.layout

	if not picker or not layout then
		return
	end

	local window = target == "preview"
	and layout.preview
	or layout.results

	if not window or not window.winid
		or not vim.api.nvim_win_is_valid(window.winid)
	then
		return
	end

	local previous_speed = picker.layout_config.scroll_speed

	picker.layout_config.scroll_speed = math.max(1, vim.api.nvim_win_get_height(window.winid))

	local scroll_action = target == "preview"
	and action_set.scroll_previewer
	or action_set.scroll_results

	local ok, err = pcall(scroll_action, prompt_bufnr, direction)

	-- restore the original scroll speed even if scrolling fails
	picker.layout_config.scroll_speed = previous_speed

	if not ok then
		vim.notify(
			"Telescope page scrolling failed: " .. tostring(err),
			vim.log.levels.WARN
		)
		return
	end

	-- refresh our custom result counter after scrolling the results
	if target == "results" then
		local status_updater = picker:get_status_updater(
			picker.prompt_win,
			picker.prompt_bufnr
		)

		status_updater({ completed = true })
	end
end

local function my_scroll_preview_page(prompt_bufnr, direction)
	scroll_page(prompt_bufnr, direction, "preview")
end

local function my_scroll_results_page(prompt_bufnr, direction)
	scroll_page(prompt_bufnr, direction, "results")
end

-- Custom result counter
local function my_get_status_text(self, opts)
	local multi_count = #self:get_multi_selection()

	local total_count = self.stats.processed or 0
	local filtered_count = self.stats.filtered or 0
	local visible_count = total_count - filtered_count

	local status_icon = ""

	if opts and not opts.completed then
		status_icon = "*"
	end

	if visible_count == 0 and total_count == 0 then
		return status_icon
	end

	local row = visible_count - (self.max_results - self:get_selection_row()) + 1

	if multi_count == 0 then
		return string.format(
			"%s %s / %s / %s",
			status_icon,
			row,
			visible_count,
			total_count
		)
	end

	return string.format(
		"%s %s / %s / %s / %s",
		status_icon,
		multi_count,
		row,
		visible_count,
		total_count
	)
end

-- Move the selection and refresh the custom result counter
local function my_move_selection(prompt_bufnr, direction)
	local status = state.get_status(prompt_bufnr)
	local picker = status.picker

	if not picker then
		return
	end

	if direction == 1 then
		actions.move_selection_next(prompt_bufnr)
	elseif direction == -1 then
		actions.move_selection_previous(prompt_bufnr)
	end

	local status_updater = picker:get_status_updater(
		picker.prompt_win,
		picker.prompt_bufnr
	)

	status_updater({ completed = true })
end

-- Resume the previous picker after selecting its current entry
local function my_select_and_resume(prompt_bufnr)
	actions.select_default(prompt_bufnr)
	builtin.resume()
end

-- Search files from the current project root
local function my_find_files()
	builtin.find_files({
		cwd = project_root(),
	})
end

-- Dynamically search workspace symbols
local function my_lsp_dynamic_workspace_symbols(user_opts)
	local opts = user_opts or {}

	local width = vim.api.nvim_win_get_width(0) / 4
	opts.fname_width = math.max(50, width)

	opts.attach_mappings = attach_tag_navigation(make_tag_item())

	builtin.lsp_dynamic_workspace_symbols(opts)
end

-- Search LSP references without immediately jumping when only one result exists
local function my_lsp_references()
	local width = vim.api.nvim_win_get_width(0) / 4

	local opts = {
		temp__scrolling_limit = 1000,
		jump_type = "never",
		fname_width = math.max(50, width),
		include_current_line = true,

		attach_mappings = attach_tag_navigation(make_tag_item()),
	}

	builtin.lsp_references(opts)
end

-- Search the current word in the current project
local function my_grep_string()
	local opts = {
		cwd = project_root(),
		temp__scrolling_limit = 1000,

		attach_mappings = attach_tag_navigation(make_tag_item()),
	}

	builtin.grep_string(opts)
end

-- Interactive project-wide text search
local function my_live_grep()
	local opts = {
		cwd = project_root(),
		temp__scrolling_limit = 1000,

		attach_mappings = attach_tag_navigation(make_tag_item()),
	}

	builtin.live_grep(opts)
end

-- Telescope configuration
local generated_file_patterns = {
	"%.cache/",
	"%.o$",
	"%.so$",
	"%.a$",
	"%.ko$",
	"%.tar%.gz$",
}

telescope.setup({
	extensions = {
		fzf = {
			fuzzy = true,
			override_generic_sorter = true,
			override_file_sorter = true,
			case_mode = "smart_case",
		},

		workspaces = {
			keep_insert = true,
		},

		-- the hierarchy plugin is loaded later through its lazy key trigger
		hierarchy = {},
	},

	defaults = {
		get_status_text = my_get_status_text,

		layout_strategy = "vertical",

		layout_config = {
			vertical = {
				preview_height = 0.5,
			},

			height = 0.95,
			width = 0.95,
			prompt_position = "bottom",
			preview_cutoff = 5,
			scroll_speed = 1,
		},

		mappings = {
			i = {
				["<Esc>"] = actions.close,

				["<Up>"] = function(prompt_bufnr)
					my_move_selection(prompt_bufnr, -1)
				end,

				["<Down>"] = function(prompt_bufnr)
					my_move_selection(prompt_bufnr, 1)
				end,

				["<PageUp>"] = function(prompt_bufnr)
					my_scroll_results_page(prompt_bufnr, -1)
				end,

				["<PageDown>"] = function(prompt_bufnr)
					my_scroll_results_page(prompt_bufnr, 1)
				end,

				["<C-Up>"] = actions.preview_scrolling_up,
				["<C-Down>"] = actions.preview_scrolling_down,

				["<C-PageUp>"] = function(prompt_bufnr)
					my_scroll_preview_page(prompt_bufnr, -1)
				end,

				["<C-PageDown>"] = function(prompt_bufnr)
					my_scroll_preview_page(prompt_bufnr, 1)
				end,

				["<C-e>"] = my_select_and_resume,

				["<Tab>"] = actions.toggle_selection + actions.move_selection_next,

				["<C-s>"] = actions.send_selected_to_qflist + actions.open_qflist,

				["<C-a>"] = actions.add_selected_to_qflist + actions.open_qflist,

			},

			n = {
				["<Up>"] = function(prompt_bufnr)
					my_move_selection(prompt_bufnr, -1)
				end,

				["<Down>"] = function(prompt_bufnr)
					my_move_selection(prompt_bufnr, 1)
				end,

				["<PageUp>"] = function(prompt_bufnr)
					my_scroll_results_page(prompt_bufnr, -1)
				end,

				["<PageDown>"] = function(prompt_bufnr)
					my_scroll_results_page(prompt_bufnr, 1)
				end,

				["<C-Up>"] = actions.preview_scrolling_up,
				["<C-Down>"] = actions.preview_scrolling_down,

				["<C-PageUp>"] = function(prompt_bufnr)
					my_scroll_preview_page(prompt_bufnr, -1)
				end,

				["<C-PageDown>"] = function(prompt_bufnr)
					my_scroll_preview_page(prompt_bufnr, 1)
				end,

				["<C-e>"] = my_select_and_resume,

				["<Tab>"] = actions.toggle_selection + actions.move_selection_next,

				["<C-s>"] = actions.send_selected_to_qflist + actions.open_qflist,

				["<C-a>"] = actions.add_selected_to_qflist + actions.open_qflist,
			},
		},
	},

	-- Keep generated-file filters local to filesearch and grep pickers
	-- do not filter LSP reference or symbols results globally
	pickers = {
		find_files = {
			file_ignore_patterns = generated_file_patterns,
		},

		live_grep = {
			file_ignore_patterns = generated_file_patterns,
		},

		grep_string = {
			file_ignore_patterns = generated_file_patterns,
		},
	},
})

-- Load the native FZF sorter
telescope.load_extension("fzf")

-- explicitly load the workspaces extension
telescope.load_extension("workspaces")

-- Telescope keymaps
local telescope_opts = {
	noremap = true,
	silent = true,
}

vim.keymap.set("n", "fg", my_lsp_dynamic_workspace_symbols,
	vim.tbl_extend("force", telescope_opts, {
		desc = "LSP: Search workspace symbols",
	})
)

vim.keymap.set("n", "fb", builtin.buffers,
	vim.tbl_extend("force", telescope_opts, {
		desc = "Telescope: Find buffers",
	})
)

vim.keymap.set("n", "ff", my_find_files,
	vim.tbl_extend("force", telescope_opts, {
		desc = "Telescope: Find files",
	})
)

vim.keymap.set("n", "fw", "<cmd>Telescope workspaces<CR>",
	vim.tbl_extend("force", telescope_opts, {
		desc = "Telescope: Find workspaces",
	})
)

vim.keymap.set("x", "fh", "<cmd>Telescope git_bcommits_range<CR>",
	vim.tbl_extend("force", telescope_opts, {
		desc = "Telescope: Git commits for selected range",
	})
)

vim.keymap.set("n", "<C-\\>s", my_grep_string,
	vim.tbl_extend("force", telescope_opts, {
		desc = "Telescope: Search current word",
	})
)

vim.keymap.set("n", "<C-\\>t", my_live_grep,
	vim.tbl_extend("force", telescope_opts, {
		desc = "Telescope: Live grep",
	})
)

vim.keymap.set("n", "<C-\\>r", my_lsp_references,
	vim.tbl_extend("force", telescope_opts, {
		desc = "Telescope: LSP references",
	})
)

local function telescope_map(mode, lhs, rhs, desc)
	vim.keymap.set(mode, lhs, rhs, {
		silent = true,
		desc = desc,
	})
end

-- Buffer search
telescope_map("n", "<leader>bb", function()
	builtin.buffers({
		sort_mru = true,
		ignore_current_buffer = true,
	})
end, "Find buffer (recently used)")


-- Include hidden files and follow symlinks when explicitly requested.
telescope_map("n", "<leader>ff", function()
	builtin.find_files({
		cwd = project_root(),
		find_command = {
			"fd",
			"--hidden",
			"--type",
			"file",
			"--follow",
		},
	})
end, "Find files including hidden")

telescope_map("n", "<leader>fr", builtin.oldfiles, "Recent files")

-- Git pickers
telescope_map("n", "<leader>gg", builtin.git_status, "Git status")
telescope_map("n", "<leader>gb", builtin.git_branches, "Git branches")
telescope_map("n", "<leader>gc", builtin.git_commits, "Repository commits")
telescope_map("n", "<leader>gC", builtin.git_bcommits, "Current file commits")

-- LSP pickers
telescope_map("n", "<leader>lS", my_lsp_dynamic_workspace_symbols, "Workspace symbols")
telescope_map("n", "<leader>lr", my_lsp_references, "Symbol references")
telescope_map("n", "<leader>ls", builtin.lsp_document_symbols, "Document symbols")

telescope_map("n", "<leader>le", function()
    builtin.diagnostics({ bufnr = 0 })
end, "Document diagnostics")

telescope_map("n", "<leader>lw", builtin.diagnostics, "Workspace diagnostics")

-- Editor and documentation search
telescope_map("n", "<leader>sc", builtin.commands, "Commands")
telescope_map("n", "<leader>sh", builtin.help_tags, "Help tags")
telescope_map("n", "<leader>sk", builtin.keymaps, "Keymaps")
telescope_map("n", "<leader>sM", builtin.man_pages, "Man pages")
telescope_map("n", "<leader>sR", builtin.registers, "Registers")

-- Project search
telescope_map("n", "<leader>ss", my_grep_string, "Search current word")
telescope_map("n", "<leader>st", my_live_grep, "Live grep")

-- Colorscheme search
telescope_map("n", "<leader>sC", builtin.colorscheme, "Colorschemes")

telescope_map("n", "<leader>sP", function()
	builtin.colorscheme({
		enable_preview = true,
	})
end, "Colorscheme preview")

-- Spelling
telescope_map("n", "<leader>zl", builtin.spell_suggest, "Spelling suggestions")

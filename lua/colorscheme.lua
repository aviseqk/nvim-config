local function do_telescope_colorscheme(colors)
	local actions = require("telescope.actions")
	local action_state = require("telescope.actions.state")
	local finders = require("telescope.finders")
	local pickers = require("telescope.pickers")
	local previewers = require("telescope.previewers")

	local conf = require("telescope.config").values

	local before_background = vim.o.background
	local before_color = vim.g.colors_name
	local need_restore = true

	colors = colors or {
		"kanagawa-wave",
		"catppuccin-mocha",
		"tokyonight-night",
	}

	local picker_opts = {}

	local bufnr = vim.api.nvim_get_current_buf()
	local path = vim.api.nvim_buf_get_name(bufnr)

	if vim.fn.buflisted(bufnr) ~= 1 then
		vim.notify(
			"Current buffer is not listed, can't do telescope-colorscheme!",
			vim.log.levels.INFO,
			{
				title = "do-telescope-colorscheme"
			}
		)
		return
	end

	-- restore the previously active colorscheme if the picker is cancelled
	local function restore_colorscheme()
		if before_color and before_color ~= "" then
			vim.cmd("colorscheme " .. vim.fn.fnameescape(before_color))
		end

		vim.o.background = before_background
	end

	-- Previewer - show current buffer content in previewer
	local previewer = previewers.new_buffer_previewer({
		get_buffer_by_name = function()
			return path
		end,

		define_preview = function(self, entry)
			if path ~= "" and vim.uv.fs_stat(path) then
				conf.buffer_previewer_maker(
					path,
					self.state.bufnr,
					{
						bufname = self.state.bufname,
					}
				)
			else
				local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)

				vim.api.nvim_buf_set_lines(self.state.bufnr, 0, -1, false, lines)
			end

			vim.cmd("colorscheme " .. entry.value)
		end,
	})

	local picker = pickers.new(picker_opts, {
		prompt_title = "Change ColorScheme",
		finder = finders.new_table({ results = colors, }),
		sorter = conf.generic_sorter(picker_opts),
		previewer = previewer,
		attach_mappings = function(prompt_bufnr)
			actions.select_default:replace(function()
				local selection = action_state.get_selected_entry()
				if selection == nil then
					vim.notify("No colorscheme selected", vim.log.levels.INFO)
					return
				end

				actions.close(prompt_bufnr)
				need_restore = false
				vim.cmd("colorscheme " .. selection.value)
			end)

			return true
		end,
	})

	-- rewrite picker.close_windows. restore color if needed
	local original_close_windows = picker.close_windows

	picker.close_windows = function(status)
		original_close_windows(status)
		if need_restore then
			restore_colorscheme()
		end
	end

	picker:find()
end

local function my_telescope_colorscheme()
	do_telescope_colorscheme({
		"kanagawa-wave",
		"catppuccin-mocha",
		"kanagawa-dragon",
		"catppuccin-frappe",
		"catppuccin-macchiato",
		"catppuccin-latte",
		"tokyonight-night",
	})
end

-- Custom colorscheme selection
vim.keymap.set("n", "fc", my_telescope_colorscheme, {
	desc = "Choose colorscheme",
})

vim.cmd("colorscheme kanagawa")

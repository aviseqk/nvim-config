-- The controller that brings all UI components for Artifact Inspector together

local M = {}

local api = vim.api

local layout = require("systems.artifacts.ui.layout")
local navigation = require("systems.artifacts.ui.navigation")
local report = require("systems.artifacts.ui.report")
local picker = require("systems.artifacts.ui.picker")
local actions = require("systems.artifacts.actions")
local analysis = require("systems.artifacts.analysis")

local tools = require("systems.artifacts.tools")

function M.open(item, reader, opts)
	local ui = layout.open()

	local closing = false
	local last_action

	local s = require("systems.artifacts.session").new(
		item,
		reader,
		opts,
		function(state)
			if closing then
				return
			end

			local id = state.action
				and state.action.id
				or "preview"

			-- redraw navigation only when selected action changes
			if id ~= last_action then
				navigation.render(ui, state)
				last_action = id
			end

			report.render(ui, state)
		end
	)

	local function close()
		if closing then
			return
		end

		closing = true

		s.close()

		vim.schedule(function()
			layout.close(ui)
		end)
	end

	local function focus(win, buf)
		if layout.owns(win, buf) then
			api.nvim_set_current_win(win)
		end
	end

	local function remember_view()
		if layout.owns(ui.report_win, ui.report_buf) then
			s.remember_view(
				api.nvim_win_call(ui.report_win, function()
					return vim.fn.winsaveview()
				end)
			)
		end
	end

	local function move_history(delta)
		if closing then
			return
		end

		remember_view()

		local entry = s.move_history(delta)

		if not entry then
			return
		end

		focus(ui.report_win, ui.report_buf)

		if layout.owns(ui.report_win, ui.report_buf) then
			api.nvim_win_call(ui.report_win, function()
				if entry.view then
					vim.fn.winrestview(entry.view)
				else
					api.nvim_win_set_cursor(ui.report_win, { 1, 0 })
				end
			end)
		end
	end

	local function run(action, new_reader, input, context)
		if closing then
			return
		end

		remember_view()

		if not s.run(action, new_reader, input, context) then
			return
		end

		if layout.owns(ui.report_win, ui.report_buf) then
			api.nvim_win_set_cursor(
				ui.report_win, { 1, 0 }
			)
		end

		focus(ui.report_win, ui.report_buf)
	end

	local function choose_reader()
		if not s.action then
			return
		end

		local generation = s.generation

		tools.choose(
			s.item,
			s.action.tool,
			opts or {},
			true,
			function(choice, err)
				if closing
					or generation ~= s.generation then
					return
				end

				if choice then
					run(nil, choice)

				elseif err then
					vim.notify(err, vim.log.levels.WARN)
				end
			end,
			picker.select
		)
	end

	-- shared mappings and lifecycle management
	for _, pair in ipairs({
		{ ui.nav_win, ui.nav_buf },
		{ ui.report_win, ui.report_buf },
	}) do
		local win, buf = unpack(pair)

		api.nvim_create_autocmd("WinClosed", {
			pattern = tostring(win),
			once = true,
			callback = close,
		})

		api.nvim_create_autocmd("BufWipeout", {
			buffer = buf,
			once = true,
			callback = close,
		})

		vim.keymap.set("n", "q", function()
			close()
			layout.close(ui)
		end, {
			buffer = buf,
			desc = "Close artifact inspector",
		})

		vim.keymap.set("n", "r", function()
			run()
		end, {
			buffer = buf,
			desc = "Refresh inspection",
		})

		vim.keymap.set("n", "<C-o>", function()
			move_history(-1)
		end, {
			buffer = buf,
			silent = true,
			desc = "Previous inspection",
		})

		vim.keymap.set("n", "[h", function()
			move_history(-1)
		end, {
			buffer = buf,
			silent = true,
			desc = "Previous inspection",
		})

		vim.keymap.set("n", "]h", function()
			move_history(1)
		end, {
			buffer = buf,
			silent = true,
			desc = "Next inspection",
		})

		if s.action then
			vim.keymap.set("n", "t", choose_reader, {
				buffer = buf,
				desc = "Choose tool executable",
			})
		end
	end

	-- report-window mappings
	vim.keymap.set("n", "a", function()
		focus(ui.nav_win, ui.nav_buf)
	end, {
		buffer = ui.report_buf,
		desc = "Focus inspection actions",
	})

	vim.keymap.set("n", "<Tab>", function()
		focus(ui.nav_win, ui.nav_buf)
	end, {
		buffer = ui.report_buf,
		desc = "Focus inspection actions",
	})

	-- navigation-window mappings
	vim.keymap.set("n", "<Tab>", function()
		focus(ui.report_win, ui.report_buf)
	end, {
		buffer = ui.nav_buf,
		desc = "Focus inspection report",
	})

	vim.keymap.set("n", "<CR>", function()
		local action = navigation.action_at(ui)

		if not action then
			return
		end

		-- operations that do not require user input
		if not action.input then
			run(action)
			return
		end

		-- parameterized inspection operations
		local generation = s.generation

		local prompts = {
			address = "ELF address (hex): ",
			section = "ELF section: ",
			symbol = "Raw ELF symbol: ",
			range = "Start stop (hex, stop exclusive): ",
		}

		vim.ui.input({
			prompt = prompts[action.input],

			default = s.inputs[action.id]
				or (action.input == "section" and ".text" or ""),
		}, function(value)
			if closing
				or value == nil
				or generation ~= s.generation then
				return
			end

			local normalized, err = actions.normalize(action, value)

			if err then
				vim.notify(err, vim.log.levels.WARN)
				return
			end

			run(action, nil, normalized)
		end)
	end, {
		buffer = ui.nav_buf,
		desc = "Inspect selected action",
	})

	local function analyze_row()
		if not s.action
			or s.state ~= "ready"
			or not s.result
			or s.result.stdout_error then

			return
		end

		local first = ui.output_first
		local last = ui.output_last

		-- ensure the report has valid output boundaries
		if type(first) ~= "number"
			or type(last) ~= "number" then

			return
		end

		local row = api.nvim_win_get_cursor(ui.report_win)[1]

		-- only actual tool output rows are actionable
		if row < first or row > last then
			return
		end

		local line = api.nvim_buf_get_lines(ui.report_buf, row - 1, row, false)[1]

		if not line then
			return
		end

		-- prevent following old addresses after a rebuild
		if not s.is_current() then
			vim.notify(
				"Artifact changed. Refresh before following an output row.",
				vim.log.levels.WARN
			)

			return
		end

		-- ET_EXEC and ET_DYN use linked address
		-- ET_REL may contain overlapping section-relative addresses
		if s.item.elf_type ~= 2
			and s.item.elf_type ~= 3 then

			vim.notify(
				"Connected address analysis requires a linked ELF (EXEC or DYN)",
				vim.log.levels.WARN
			)

			return
		end

		-- follow a source location from addr2line
		if s.action.id == "addr2line" then
			local path, lnum = analysis.source(line)

			if not path then
				vim.notify(
					"No accessible absolute source location on this row",
					vim.log.levels.WARN
				)

				return
			end

			local ok, err = pcall(vim.cmd.tabedit, {
				args = { path },

				magic = {
					file = false,
					bar = false,
				},
			})

			if not ok then
				vim.notify(tostring(err), vim.log.levels.WARN)
				return
			end

			if lnum <= api.nvim_buf_line_count(0) then
				api.nvim_win_set_cursor(0, { lnum, 0 })
			else
				vim.notify(
					"Source line no longer exists in this file",
					vim.log.levels.WARN
				)
			end

			return
		end

		-- extract a symbol or address from the current action
		local ctx = analysis.selection(s.action, line)

		if not ctx then
			return
		end

		ctx.item = s.item

		local generation = s.generation

		picker.select(
			analysis.choices(ctx),
			{
				prompt =
					"Analyze " .. (ctx.symbol or ctx.address),

				format_item = function(choice)
					return choice.label
				end,
			},
			function(choice)
				if closing or generation ~= s.generation then
					return
				end

				local action = actions.by_id(s.item, choice.id)

				if action then
					run(action, nil, choice.input, ctx)
				end
			end
		)
	end

	vim.keymap.set("n", "<CR>", analyze_row, {
		buffer = ui.report_buf,
		desc = "Analyze output row or open source",
	})

	-- automatically run the initial inspection
	s.run()

	return ui.report_buf
end

return M

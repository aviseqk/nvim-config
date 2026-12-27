-- The controller that brings all UI components for Artifact Inspector together

local M = {}

local api = vim.api

local layout = require("systems.artifacts.ui.layout")
local navigation = require("systems.artifacts.ui.navigation")
local report = require("systems.artifacts.ui.report")
local picker = require("systems.artifacts.ui.picker")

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

	local function run(action, new_reader, input)
		if closing then
			return
		end

		s.run(action, new_reader, input)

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

		tools.choose(
			s.item,
			s.action.tool,
			opts or {},
			true,
			function(choice, err)
				if closing then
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

		vim.ui.input({
			prompt = action.input == "address"
				and "ELF address (hex): "
				or "ELF section: ",

			default = s.inputs[action.id]
				or (action.input == "section" and ".text" or ""),
		}, function(value)
			if closing
				or value == nil
				or generation ~= s.generation then
				return
			end

			local normalized, err =
				require("systems.artifacts.actions").normalize(
					action, value
				)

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

	-- automatically run the initial inspection
	s.run()

	return ui.report_buf
end

return M

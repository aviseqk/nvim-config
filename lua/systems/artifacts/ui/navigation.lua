-- This module implements the persistent action sidebar,
-- generating sidebar ui from action registry

local M = {}

local api = vim.api

local actions = require("systems.artifacts.actions")
local layout = require("systems.artifacts.ui.layout")

local ns = api.nvim_create_namespace("ArtifactNavigation")

function M.entries(item)
	local entries = {}
	local group

	for _, action in ipairs(actions.list(item)) do
		if action.group ~= group then
			group = action.group

			entries[#entries + 1] = {
				heading = group,
			}
		end

		entries[#entries + 1] = {
			action = action,
		}
	end

	return entries
end

function M.render(ui, s)
	local lines = {}
	local headings = {}
	local active = 1

	ui.rows = {}

	for _, entry in ipairs(M.entries(s.item)) do
		local row = #lines + 1

		if entry.heading then
			lines[row] = "  " .. entry.heading:upper()

			headings[#headings + 1] = row
		else
			local action = entry.action

			local selected = s.action and s.action.id == action.id

			lines[row] =
				(selected and "> " or "  ")
				.. (action.label or action.name)

			ui.rows[row] = action

			if selected then
				active = row
			end
		end
	end

	if #lines == 0 then
		lines = { "  Raw byte preview" }
	end

	lines[#lines + 1] = ""

	if s.action then
		lines[#lines + 1] = "  Enter  Select"
		lines[#lines + 1] = "  t      Tool executable"
		lines[#lines + 1] = "  ga     Find action"
		lines[#lines + 1] = "  gs     Find symbol"
		lines[#lines + 1] = "  gS     Find section"
	end

	lines[#lines + 1] = "  Tab    Switch pane"
	lines[#lines + 1] = "  r      Refresh"
	lines[#lines + 1] = "  q      Close inspector"

	layout.write(ui.nav_buf, lines)

	api.nvim_buf_clear_namespace(
		ui.nav_buf,
		ns, 0, -1
	)

	for _, row in ipairs(headings) do
		api.nvim_buf_set_extmark(
			ui.nav_buf,
			ns, row - 1, 0,
			{
				end_col = #lines[row],
				hl_group = "Title",
			}
		)
	end

	api.nvim_buf_set_extmark(
		ui.nav_buf,
		ns, active - 1, 0,
		{
			line_hl_group = "Visual",
			priority = 100,
		}
	)

	if layout.owns(ui.nav_win, ui.nav_buf) then
		api.nvim_win_set_cursor(
			ui.nav_win,
			{ active, 0 }
		)
	end
end

function M.action_at(ui)
	local row = api.nvim_win_get_cursor(ui.nav_win)[1]

	return ui.rows[row]
end

return M

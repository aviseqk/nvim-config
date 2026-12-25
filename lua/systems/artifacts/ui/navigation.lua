-- This module implements the persistent action sidebar

local M = {}

local api = vim.api

local actions = require("systems.artifacts.actions")
local layout = require("systems.artifacts.ui.layout")

local ns = api.nvim_create_namespace("ArtifactNavigation")

local short_names = {
	segments = "Program headers",
	architecture = "Architecture info",
}

function M.render(ui, s)
	local list = actions.list(s.item)

	local lines = { "", "  ELF VIEWS", "", }

	if #list == 0 then
		lines = { "", "  Raw byte preview",}
	end

	local active = 2

	for i, action in ipairs(list) do
		local selected = s.action and s.action_id == action.id

		lines[#lines + 1] =
			(selected and "> " or "  ")
			.. (short_names[action.id] or action.name)

		if selected then
			active = i + 3
		end
	end

	lines[#lines + 1] = ""

	if #list > 0 then
		lines[#lines + 1] = "  Enter  Select"
		lines[#lines + 1] = "  t      Reader"
	end

	lines[#lines + 1] = "  Tab    Switch pane"
	lines[#lines + 1] = "  r      Refresh"
	lines[#lines + 1] = "  q      Close inspector"

	layout.write(ui.nav_buf, lines)

	api.nvim_buf_clear_namespace(
		ui.nav_buf,
		ns, 0, -1
	)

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

function M.action_at(ui, s)
	local row = api.nvim_win_get_cursor(ui.nav_win)[1]

	return actions.list(s.item)[row - 3]
end

return M

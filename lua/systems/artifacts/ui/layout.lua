-- This module manages Neovim buffers, windows and tabs for the artifact inspector

local M = {}

local api = vim.api

local base = require("systems.inspector")

M.buffer = base.buffer
M.write = base.write
M.configure = base.configure

function M.open()
	-- create a dedicated tab without modifying the source tab
	vim.cmd("tab split")

	local report_win = api.nvim_get_current_win()

	vim.wo[report_win].winfixbuf = false
	vim.wo[report_win].winfixwidth = false
	vim.wo[report_win].winfixheight = false

	local report_buf = M.buffer("artifactinspect")

	api.nvim_win_set_buf(report_win, report_buf)

	M.configure(report_win, " Artifact Inspector")

	-- Tab synchronization may have opened a file explorer while creating the inspector tab.
	-- Remove it only from this dedicated tab.
	local tab = api.nvim_get_current_tabpage()

	for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
	    if win ~= report_win then
		local buf = api.nvim_win_get_buf(win)

		if vim.bo[buf].filetype == "NvimTree" then
		    api.nvim_win_close(win, false)
		end
	    end
	end

	-- Create the navigation sidebar
	local nav_buf = M.buffer("artifactnav")

	local width = math.min(34, math.max(12, math.floor(vim.o.columns * 0.32)))

	local nav_win = api.nvim_open_win(nav_buf, false, {
		win = report_win,
		split = "left",
		width = width,
	})

	M.configure(nav_win, " Inspection actions")

	vim.wo[nav_win].winfixwidth = true
	vim.wo[nav_win][0].cursorline = true

	return {
		report_buf = report_buf,
		report_win = report_win,

		nav_buf = nav_buf,
		nav_win = nav_win,

		tab = api.nvim_get_current_tabpage(),
	}
end

function M.owns(win, buf)
	return api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf
end

function M.close(ui)
	for _, pair in ipairs({
		{ ui.nav_win, ui.nav_buf },
		{ ui.report_win, ui.report_buf },
	}) do
		local win, buf = unpack(pair)

		if M.owns(win, buf) then
			local ok = pcall(api.nvim_win_close, win, false)

			-- if this is the final editor window, leave an ordinary empty buffer
			if not ok and M.owns(win, buf) then
				api.nvim_win_set_buf(
					win,
					api.nvim_create_buf(true, false)
				)
			end
		end
	end
end

return M

-- This module implement the floating selection interface

local M = {}

local api = vim.api

local layout = require("systems.artifacts.ui.layout")

function M.select(items, opts, callback)
	if #items == 0 then
		return
	end

	local buf = layout.buffer("artifactpicker")
	local lines = {}

	for i, item in ipairs(items) do
		lines[i] = (opts.format_item or tostring)(item)
	end

	layout.write(buf, lines)

	local width = math.max(1, math.min(vim.o.columns - 4, 110))

	local height = math.max(1, math.min(vim.o.lines - 6, 14))

	local win = api.nvim_open_win(buf, true, {
		relative = "editor",

		row = math.max(
			0,
			math.floor((vim.o.lines - height) / 2) - 1
		),

		col = math.max(
			0,
			math.floor((vim.o.columns - width) / 2) - 1
		),

		width = width,
		height = height,

		border = "rounded",

		title = " " .. (opts.prompt or "Select") .. " ",
		title_pos = "center",

		style = "minimal",
		zindex = 60,
	})

	layout.configure(win)

	vim.wo[win][0].cursorline = true
	vim.wo[win][0].wrap = true

	local function finish(choice)
		if layout.owns(win, buf) then
			api.nvim_win_close(win, true)
		end

		if choice then
			callback(choice)
		end
	end

	vim.keymap.set("n", "<CR>", function()
		local row = api.nvim_win_get_cursor(win)[1]

		finish(items[row])
	end, {
		buffer = buf,
		desc = "Select reader",
	})

	for _, key in ipairs({ "q", "<Esc>"  }) do
		vim.keymap.set("n", key, function()
			finish()
		end, {
			buffer = buf,
			desc = "Cancel reader selection",
		})
	end

	-- avoid leaving an orphaned floating selector when focus moves to another window
	api.nvim_create_autocmd("WinLeave", {
		buffer = buf,
		once = true,

		callback = function()
			vim.schedule(function()
				if layout.owns(win, buf) then
					api.nvim_win_close(win, true)
				end
			end)
		end,
	})

	return win
end

return M

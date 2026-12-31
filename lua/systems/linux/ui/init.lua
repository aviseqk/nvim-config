-- Linux Kernel-Inspector

local M = {}

local api = vim.api

local base = require("systems.inspector")
local context = require("systems.linux.context")

-- Available inspector pages
local pages = {
	{ "H", "Home" },
	{ "S", "Source" },
	{ "B", "Build" },
	{ "G", "Generated" },
	{ "?", "Help" },
}

function M.open()
	local origin = api.nvim_get_current_win()
	local source = api.nvim_get_current_buf()

	local data, err = context.collect(source)

	if not data then
		return vim.notify(err, vim.log.levels.WARN)
	end

	-- preserve the original source tab and its layout and create a dedicated inspector tab
	vim.cmd("tab split")

	local win = api.nvim_get_current_win()

	vim.wo[win].winfixbuf = false

	local buf = base.buffer("linuxinspect")
	api.nvim_win_set_buf(win, buf)

	base.configure(win)

	-- remove an automatically synced explorer only from the newly created inspector tab
	for _, w in ipairs(api.nvim_tabpage_list_wins(0)) do
		if w ~= win then
			local other = api.nvim_win_get_buf(w)

			if vim.bo[other].filetype == "NvimTree" then
				api.nvim_win_close(w, false)
			end
		end
	end

	local wo = vim.wo[win][0]

	wo.wrap = true
	wo.linebreak = true
	wo.breakindent = true

	-- Hide end-of-buffer markers in this window only.
	vim.opt_local.fillchars:append("eob: ")

	local renderer = require("systems.linux.ui.render")

	local page
	local links = {}
	local views = {}

	-- Switch or refresh an inspector page.
	local function render(key, reset)
		if reset then
			views = {}
		elseif page then
			views[page] = vim.fn.winsaveview()
		end

		page = key

		-- Give each inspector a unique, meaningful buffer name.
		local label = (data.profile or "source"):gsub(
			"[^%w_.%-]",
			"_"
		)

		local name = (
			"linux-inspector://%d/Linux Inspector [%s]"
		):format(buf, label)

		if api.nvim_buf_get_name(buf) ~= name then
			api.nvim_buf_set_name(buf, name)
		end

		-- Persistent page navigation.
		local bar = " Linux  "

		for _, item in ipairs(pages) do
			local hl = item[1] == page
			    and "TabLineSel"
			    or "WinBar"

			bar = bar .. ("%%#%s# %s (%s) "):format(
				hl,
				item[2],
				item[1]
			)
		end

		wo.winbar = bar
		    .. "%#WinBar#%= r Refresh  q Close "

		-- Keep overview and help pages visually clean.
		wo.cursorline = page ~= "H" and page ~= "?"

		local first

		links, first = renderer.draw(buf, data, page)

		-- Restore the page's previous cursor and scroll position.
		vim.fn.winrestview(views[page] or {
			lnum = first,
			col = 0,
			topline = 1,
		})
	end

	local function action(key)
		-- resolve against the original source buffer
		local fresh, reason = context.collect(source)

		if not fresh then
			return vim.notify(reason, vim.log.levels.WARN)
		end

		-- Avoid acting on an outdated profile or file listing.
		local changed = not vim.deep_equal(data, fresh)

		if key == "r" or changed then
			data = fresh

			render(page, changed)

			if key ~= "r" then
				vim.notify("Context changed. Select again.")
			end

			return
		end

		local row = links[vim.fn.line(".")]

		if not row then
			return
		end

		if key == "y" then
			vim.fn.setreg('"', row.path)

			return vim.notify(row.path)
		end

		-- Binary inspection will be delegated to the ArtifactInspector later
		if row.binary or row.state ~= "file" then
			return vim.notify("Only available text files can be viewed")
		end

		vim.cmd.sview({
			args = {
				vim.fn.fnameescape(row.path),
			},
			mods = {
				vertical = key == "v",
			},
		})
	end

	-- Inspector Page Navigation
	for _, item in ipairs(pages) do
		vim.keymap.set("n", item[1], function()
			render(item[1])
		end, {
			buffer = buf,
		})
	end

	-- file operations and context refresh
	for _, key in ipairs({
		"<CR>", "s", "v", "y", "r",
	}) do
		vim.keymap.set("n", key, function()
			action(key)
		end, {
			buffer = buf,
		})
	end

	vim.keymap.set("n", "q", function()
		vim.cmd.close()

		if api.nvim_win_is_valid(origin) then
			api.nvim_set_current_win(origin)
		end
	end, {
		buffer = buf,
	})

	render("H")
end

return M

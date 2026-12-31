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

	-- preserve the original source tab and its layout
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

	wo.cursorline = true
	wo.wrap = true

	local page = "H"

	-- associate displayed rows with strcutured file entries
	local links = {}

	local function render(key)
		page = key
		links = {}

		-- a persistent horizontal navigation bar
		local bar = " Linux  "

		for _, item in ipairs(pages) do
			local hl = item[1] == page
				and "TabLineSel" or "WinBar"

			bar = bar .. ("%%#%s# %s (%s) "):format(
				hl, item[2], item[1]
			)
		end

		wo.winbar = bar .. "%#WinBar#%= r Refresh  q Close "

		local lines = {
			"Profile: " .. (data.profile or "-") .. " (" .. data.selection .. ")",
			"File: " .. data.source,
			"",
		}

		local function put(label, value)
			if value then
				table.insert(lines, label .. ": " .. value)
			end
		end

		-- HOMEPAGE
		if page == "H" then
			put("Source", data.root)
			put("Build", data.build)

			local m = data.identity or {}

			put("Architecture", m.arch)
			put("UTS_MACHINE", m.machine)
			put("kernel.release", m.release)
			put("UTS_RELEASE", m.uts)
			put("Configured compiler", m.compiler_at_config_time)
			put("Recorded toolchain", m.compiler)

		-- HELP PAGE
		elseif page == "?" then
			vim.list_extend(lines, {
				"H Home    S Source    B Build    G Generated",
				"Enter/s horizontal view    v vertical view",
				"y copy path    r refresh    q close inspector",
				"/ search current page    n/N repeat search",
				"THIS IS A TODO - ADD DOCUMENTATION HERE"
			})

		-- FILE NAVIGATION PAGES
		else
			for _, row in ipairs(data.rows) do
				local build = row.section == "BUILD CANDIDATES"

				local visible =
					(page == "S" and not build)
					or (page == "B" and build)
					or (
						page == "G"
						and build
						and row.name:match("^include/")
					)

				if visible then
					local state = row.binary
						and row.state == "file"
						and "binary" or row.state

					table.insert(
						lines,
						("  %-11s %s"):format(state, row.name)
					)

					links[#lines] = row
				end
			end

			if #lines == 3 then
				table.insert(lines, "No entries for this selection.")
			end
		end

		base.write(buf, lines)

		-- put the cursor on the first actionable entry
		api.nvim_win_set_cursor(win, { links[4] and 4 or 1, 0 })
	end

	local function action(key)
		-- resolve against the original source buffer
		local fresh, reason = context.collect(source)

		if not fresh then
			return vim.notify(reason, vim.log.levels.WARN)
		end

		-- Avoid acting on an outdated profile or file listing.
		if key == "r" or not vim.deep_equal(data, fresh) then
			data = fresh

			render(page)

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

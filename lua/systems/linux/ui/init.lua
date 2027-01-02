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
	{ "C", "Config" },
	{ "P", "Revision" },
	{ "?", "Help" },
}

-- Keep the dedicated inspector tab free of synchronized file explorer windows without affecting source tabs.
local function isolate_sidebar(win, buf)
	local tab = api.nvim_get_current_tabpage()

	local group = api.nvim_create_augroup(
		"LinuxSidebar" .. buf,
		{ clear = true }
	)

	local function prune()
		if not api.nvim_win_is_valid(win)
		    or api.nvim_win_get_buf(win) ~= buf
		    or api.nvim_get_current_tabpage() ~= tab
		then
			return
		end

		for _, w in ipairs(api.nvim_tabpage_list_wins(tab)) do
			if w ~= win and api.nvim_win_is_valid(w) then
				local other = api.nvim_win_get_buf(w)
				local ft = vim.bo[other].filetype

				if ft == "NvimTree"
				    and api.nvim_win_get_config(w).relative == ""
				then
					api.nvim_win_close(w, false)
				end
			end
		end
	end

	-- Handle tab synchronization and subsequently
	-- created file explorer windows.
	api.nvim_create_autocmd({ "TabEnter", "WinNew" }, {
		group = group,

		callback = function()
			if api.nvim_get_current_tabpage() == tab then
				vim.schedule(prune)
			end
		end,
	})

	-- Remove the inspector's autocommands when it is destroyed.
	api.nvim_create_autocmd("BufWipeout", {
		group = group,
		buffer = buf,
		once = true,

		callback = function()
			api.nvim_del_augroup_by_id(group)
		end,
	})

	-- Handle windows created while opening the inspector.
	vim.schedule(prune)
end

function M.open(initial, target)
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

	isolate_sidebar(win, buf)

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

	-- generated files belonging to this inspection
	local generated
	local warning

	local request = 0
	local config

	-- Switch or refresh an inspector page.
	local function render(key, reset)
		if key == "G" then
			local rows, note = require(
				"systems.linux.generated"
			).list(data)

			-- A changed inventory invalidates the previous row position.
			if not vim.deep_equal(rows, generated)
			    or note ~= warning
			then
				views.G = nil

				if page == "G" then
					page = nil
				end
			end

			generated = rows
			warning = note
		end

		if reset then
			views = {}
		elseif page then
			views[page] = vim.fn.winsaveview()
		end

		page = key

		request = request + 1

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

		if page == "P" then
			local ticket = request

			links = {}

			base.write(buf, {
				"  Reading Git revision and local branches...",
			})

			require("systems.linux.provenance").inspect(
				data,
				function(p)
					if ticket ~= request
					    or not api.nvim_win_is_valid(win)
					    or api.nvim_win_get_buf(win) ~= buf
					then
						return
					end

					local fresh = api.nvim_buf_is_valid(source)
					    and context.collect(source)

					if not vim.deep_equal(data, fresh) then
						base.write(buf, {
							"  Context changed. Press r to refresh.",
						})

						return
					end

					renderer.draw(
						buf,
						data,
						"P",
						nil,
						nil,
						p
					)

					api.nvim_win_set_cursor(win, { 1, 0 })
				end
			)

			return
		end

		local first

		if page == "C" then
			local note

			config, note = require("systems.linux.config").read(data)

			links, first = renderer.draw(buf, data, page, nil, note, nil, config, target)

			if target or not config then
				views.C = nil
			end

			target = nil
		else
			links, first = renderer.draw(buf, data, page, generated, warning)
		end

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
		local navigate = key == "G"
		    or key == "P"
		    or key == "C"

		if key == "r" or changed or navigate then
			if page == "C" and not changed then
				local old = links[vim.fn.line(".")]

				target = old and old.name
			end

			data = fresh

			render(
				navigate and key or page,
				changed
			)

			if key ~= "r" and not navigate then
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

		if page == "C" then
			local latest = require("systems.linux.config").read(data)

			if not latest
			    or not vim.deep_equal(latest.lines, config.lines)
			then
				target = row.name

				render("C")

				return vim.notify("Configuration changed. Select again.")
			end

			local view = base.buffer("linuxconfigview")

			base.write(view, config.lines)

			vim.cmd(key == "v" and "vsplit" or "split")

			api.nvim_win_set_buf(0, view)

			api.nvim_win_set_cursor(0, { row.lnum, 0, })

			vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = view })

			return
		end

		-- Generated files may disappear during a kernel rebuild.
		if page == "G" then
			local st = vim.uv.fs_stat(row.path)

			if not st or st.type ~= "file" then
				render("G")

				return vim.notify(
					"File unavailable. Generated page refreshed."
				)
			end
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
			local key = item[1]

			if key == "G" or key == "P" or key == "C" then
				action(key)
			else
				render(key)
			end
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

	-- Kconfig and Kbuild related in-editor search with either config value provided or under cursor
	for _, key in ipairs({
		"K", "M",
	}) do
		vim.keymap.set("n", key, function()
			local row = links[vim.fn.line(".")]

			if page ~= "C" or not row then
				return vim.notify(
					"Choose a Config row"
				)
			end

			require("systems.linux.kconfig").jump(
				data.root,
				row.name,
				key == "M"
			)
		end, {
			buffer = buf,
		})
	end


	-- compare current profile's kernel config with external config (a profile or external path, etc)
	vim.keymap.set("n", "D", function()
		if page ~= "C" then
			return vim.notify("Open Config (C) first")
		end

		if not api.nvim_buf_is_valid(source) then
			return vim.notify("Source closed")
		end

		require("systems.linux.compare").from_config(source, data)
	end, {
		buffer = buf,
		desc = "Compare kernel configurations",
	})

	-- Fuzzy-search the current inspector page.
	vim.keymap.set("n", "<C-f>", function()
		local ok, builtin = pcall(
			require,
			"telescope.builtin"
		)

		if not ok then
			return vim.notify("Use / to search this page")
		end

		builtin.current_buffer_fuzzy_find({
			prompt_title = "Linux Inspector",
			previewer = false,
		})
	end, {
		buffer = buf,
		desc = "Search Linux inspector page",
	})

	vim.keymap.set("n", "q", function()
		vim.cmd.close()

		if api.nvim_win_is_valid(origin) then
			api.nvim_set_current_win(origin)
		end
	end, {
		buffer = buf,
	})

	render(initial or "H")
end

return M

-- This module is responsible for providing facilities within editor and source
-- to locate the Kbuild and the selected or provided config option

local M = {}

local api = vim.api

local function warn(msg)
	vim.notify(msg, vim.log.levels.WARN)
end

-- find a configuration declaration or build-system reference
function M.jump(root, symbol, make)
	local name = symbol and symbol:match("^CONFIG_([%w_]+)$")

	if not name then
		return warn("Choose a CONFIG_* symbol")
	end

	if vim.fn.executable("rg") == 0 then
		return warn("Install ripgrep for Linux navigation")
	end

	local args = {
		"rg",
		"--no-config",
		"--no-ignore",
		"--json",
		"--case-sensitive",
	}

	local pattern =
		[[^\s*(menu)?config\s+]]
		.. name
		.. [[\s*(#.*)?$]]

	local globs = { "Kconfig", "Kconfig.*", }

	if make then
		pattern = [[^[^#]*\b]]
		.. symbol
		.. [[\b]]

		globs = {
			"Makefile", "Makefile.*", "Kbuild", "Kbuild.*", "*.mk",
		}
	end

	for _, glob in ipairs(globs) do
		vim.list_extend(args, {
			"-g", glob,
		})
	end

	vim.list_extend(args, {
		"-e", pattern, ".",
	})

	local win = api.nvim_get_current_win()
	local buf = api.nvim_get_current_buf()
	local tick = api.nvim_buf_get_changedtick(buf)

	-- prevent stale search results from changing another buffer
	local function current()
		return api.nvim_win_is_valid(win)
			and api.nvim_win_get_buf(win) == buf
			and api.nvim_buf_get_changedtick(buf) == tick
	end

	local function jump(hit)
		if not hit or not current() then
			return
		end

		local path = vim.fs.joinpath(root, hit.file)

		if vim.fn.filereadable(path) ~= 1 then
			return warn("File moved. Search again")
		end

		api.nvim_set_current_win(win)

		vim.cmd.split({
			args = {
				vim.fn.fnameescape(path),
			},
			mods = { vertical = true, },
		})

		local line = api.nvim_buf_get_lines(
			0, hit.num -1, hit.num, false
		)[1]

		if line ~= hit.text then
			return warn("Source changed. Search again.")
		end

		api.nvim_win_set_cursor(0, { hit.num, 0, })

		vim.cmd("normal! zz")
	end

	local ok, err = pcall(
		vim.system,
		args,
		{
			cwd = root,
			text = true,
			timeout = 15000,
		},
		vim.schedule_wrap(function(r)
			if not current()
				or api.nvim_get_current_win() ~= win
			then
				return
			end

			if r.code ~= 0 and r.code ~= 1 then
				return warn(
					"rg failed: "
					.. vim.trim(r.stderr or "")
					.. " (exit "
					.. r.code
					.. ")"
				)
			end

			local hits = {}

			for line in (r.stdout or ""):gmatch("[^\n]+") do
				local event = vim.json.decode(line)

				if event.type == "match" then
					local d = event.data

					if d.path.text and d.lines.text then
						hits[#hits + 1] = {
							file = d.path.text:gsub("^%./", ""),
							num = d.line_number,
							text = d.lines.text:gsub("[\r\n]+$", ""),
						}
					end
				end
			end

			local what = make
				and "build references"
				or "Kconfig definitions"

			if #hits == 0 then
				return warn(
					"No " .. what .. " found for "
					.. symbol .. " in current source"
				)
			end

			if #hits == 1 then
				return jump(hits[1])
			end

			table.sort(hits, function(a, b)
				if a.file == b.file then
					return a.num < b.num
				end

				return a.file < b.file
			end)

			vim.ui.select(hits, {
				prompt = symbol
					.. " — "
					.. what .. " in current source",

				format_item = function(h)
					return ("%s:%d  %s"):format(
						h.file,
						h.num,
						vim.trim(h.text)
					)
				end,
			}, jump)
		end)
	)

	if not ok then
		warn(tostring(err))
	end
end

-- resolve an explicitly supplied CONFIG_* name or symbol under the cursor
local function symbol_at_cursor(arg)
	if arg ~= "" then
		return arg
	end

	local ok, word = pcall(vim.fn.expand, "<cword>")

	if not ok or type(word) ~= "string" then
		return ""
	end

	-- kconfig declarations and dependency expressions omit the `CONFIG_` prefix
	if vim.fn.expand("%:t"):match("^Kconfig")
		and word:match("^[A-Z0-9_][%w_]*$")
		and not word:match("^CONFIG_")
	then
		return "CONFIG_" .. word
	end

	return word
end

-- navigate to Kconfig declaration or Kbuild reference
function M.command(arg, make)
	local d, err = require("systems.linux.context").collect(0)

	if not d then
		return warn(err)
	end

	M.jump(d.root, symbol_at_cursor(arg), make)
end

-- display the selected build's configuration value (enabled, module or disabled) without leaving the current source window
function M.peek(arg)
	local name = symbol_at_cursor(arg or "")

	if not name:match("^CONFIG_[%w_]+$") then
		return warn("Place the cursor over a Kconfig symbol or CONFIG_* name")
	end

	local d, err = require("systems.linux.context").collect(0)

	if not d then
		return warn(err)
	end

	local c, why = require("systems.linux.config").read(d)

	if not c then
		return warn(why)
	end

	local row = c.by_name[name]

	local labels = {
		y = "enabled",
		m = "module",
		n = "disabled",
	}

	local value = "<absent>"
	local path = vim.fn.fnamemodify(c.path, ":~")

	if row then
		local label = labels[row.value]

		value = row.value
			.. (label and " (" .. label .. ")" or "")

		path = path .. ":" .. row.lnum
	end

	vim.lsp.util.open_floating_preview({
		name .. " = " .. value,
		"Profile: " .. d.profile,
		path,
	}, "plaintext", {
		border = "rounded",
		focusable = false,
		max_width = 86,
		max_height = 8,

		close_events = {
			"CursorMoved", "InsertEnter", "BufLeave", "WinLeave",
		},
	})
end

return M

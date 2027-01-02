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

-- resolve a symbol from a normal Linux source buffer
function M.command(arg, make)
	local d, err = require("systems.linux.context").collect(0)

	if not d then
		return warn(err)
	end

	if arg == "" then
		local ok, word = pcall(vim.fn.expand, "<cword>")

		arg = ok and word or ""

		-- Kconfig files use bare symbol names
		if vim.fn.expand("%:t"):match("^Kconfig")
			and arg:match("^[%w_]+$")
		then
			arg = "CONFIG_" .. arg
		end
	end

	M.jump(d.root, arg, make)
end

return M

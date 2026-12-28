-- This module is the generic interactive frontend, it knows nothing speficic about ELF symbols
-- or sections. It just receives a collection of items, a display function and a search text function
-- and a selection callback

local M = {}

local api = vim.api

local layout = require("systems.artifacts.ui.layout")

local ns = api.nvim_create_namespace("ArtifactSearchSelection")

function M.open(items, opts, callback)
	local origin = api.nvim_get_current_win()

	local width = math.min(120, vim.o.columns - 4)
	local height = math.min(15, vim.o.lines - 8)

	if width < 20 or height < 2 then
		vim.notify(
			"Not enough space for artifact search",
			vim.log.levels.WARN
		)

		return
	end

	local row = math.floor( (vim.o.lines - height - 5) / 2 )
	local col = math.floor( (vim.o.columns - width - 2) / 2 )

	-- read-only results window.
	local results = layout.buffer("artifactsearchresults")

	local result_win = api.nvim_open_win(results, false, {
		relative = "editor",
		row = row + 3,
		col = col,
		width = width,
		height = height,
		style = "minimal",
		border = "rounded",
		title = " Results ",
		focusable = false,
		zindex = 65,
	})

	layout.configure(result_win)

	-- editable search input window
	local query = layout.buffer("artifactsearch")

	vim.bo[query].modifiable = true

	local query_win = api.nvim_open_win(query, true, {
		relative = "editor",
		row = row,
		col = col,
		width = width,
		height = 1,
		style = "minimal",
		border = "rounded",
		title = " " .. opts.prompt .. " ",
		zindex = 66,
	})

	layout.configure(query_win)

	local visible = {}
	local selected = 1

	local generation = 0
	local closed = false
	local scanning = true
	local query_tick

	local function highlight()
		api.nvim_buf_clear_namespace(
			results, ns, 0, -1
		)

		if not scanning and #visible > 0 then
			api.nvim_buf_set_extmark(
				results, ns, selected - 1, 0,
				{ line_hl_group = "Visual", priority = 100, }
			)
		end
	end

	local function title(value)
		api.nvim_win_set_config(result_win, {
			title = value,
		})
	end

	local function refresh()
		if closed
			or not layout.owns(result_win, results)
			or not layout.owns(query_win, query) then

			return
		end

		query_tick = api.nvim_buf_get_changedtick(query)

		generation = generation + 1
		local request = generation
		scanning = true

		visible = {}
		selected = 1

		layout.write(results, { "Searching..." })

		highlight()

		local phrase = vim.trim(
			(
				api.nvim_buf_get_lines(
					query, 0, 1, false
				)[1] or ""
			):lower()
		)

		local terms = vim.split(phrase, "%s+", { trimempty = true })

		local pos = 1
		local count = 0

		local exact = {}
		local other = {}

		local function batch()
			if closed or request ~= generation then
				return
			end

			for _ = 1, 3000 do
				local item = items[pos]

				if not item then
					scanning = false

					local lines = {}

					-- prefer contiguous phrase mathces.
					for _, group in ipairs({ exact, other }) do
						for _, entry in ipairs(group) do
							if #visible == 200 then
								break
							end

							visible[#visible + 1] = entry

							lines[#lines + 1] =
								opts.format_item(entry):gsub("[%c]", "?")
						end
					end

					title(string.format(
						" %d matches · showing %d · Enter / Ctrl-j,k / Esc ",
						count,
						#lines
					))

					layout.write(results, #lines > 0 and lines or { "No matches" })

					api.nvim_win_set_cursor(result_win, { 1, 0 })

					highlight()

					return
				end

				local haystack = opts.search_text(item)
				local match = true

				-- all search items must match
				for _, term in ipairs(terms) do
					if not haystack:find(term, 1, true) then
						match = false
						break
					end
				end

				if match then
					count = count + 1

					local group = haystack:find(phrase, 1, true) and exact or other

					if #group < 200 then
						group[#group + 1] = item
					end
				end

				pos = pos + 1
			end

			vim.schedule(batch)
		end

		batch()
	end

	local function close(choice)
		if closed then
			return
		end

		closed = true

		if layout.owns(query_win, query) then
			if api.nvim_get_current_win() == query_win then
				vim.cmd.stopinsert()
			end

			api.nvim_win_close(query_win, true)
		end

		if layout.owns(result_win, results) then
			api.nvim_win_close(result_win, true)
		end

		if choice and api.nvim_win_is_valid(origin) then
			api.nvim_set_current_win(origin)

			callback(choice)
		end
	end

	local function move(delta)
		if scanning or #visible == 0 then
			return
		end

		selected = math.min(
			#visible,
			math.max(1, selected + delta)
		)

		api.nvim_win_set_cursor(result_win, { selected, 0 })

		highlight()
	end

	local function map(mode, key, fn)
		vim.keymap.set(mode, key, fn, {
			buffer = query,
			silent = true,
		})
	end

	for _, key in ipairs({ "<C-j>", "<Down>" }) do
		map({ "n", "i" }, key, function()
			move(1)
		end)
	end

	for _, key in ipairs({ "<C-k>", "<Up>" }) do
		map({ "n", "i" }, key, function()
			move(-1)
		end)
	end

	map({ "n", "i" }, "<CR>", function()
		-- prevent selection from an outdated search result
		if query_tick ~= api.nvim_buf_get_changedtick(query) then
			refresh()
			return
		end

		if not scanning and visible[selected] then
			close(visible[selected])
		end
	end)

	map({ "n", "i" }, "<Esc>", function()
		close()
	end)

	map("n", "q", function()
		close()
	end)

	-- automatically update results as query changes
	api.nvim_create_autocmd({
		"TextChanged",
		"TextChangedI",
		"TextChangedP",
	}, {
		buffer = query,
		callback = refresh,
	})

	-- do not leave an abandoned search popup open
	api.nvim_create_autocmd({
		"WinLeave",
		"BufWipeout",
	}, {
		buffer = query,
		once = true,
		callback = function()
			vim.schedule(function()
				close()
			end)
		end,
	})

	api.nvim_create_autocmd("WinClosed", {
		pattern = tostring(result_win),
		once = true,
		callback = function()
			closed = true

			vim.schedule(function()
				if layout.owns(query_win, query) then
					api.nvim_win_close(query_win, true)
				end
			end)
		end,
	})

	refresh()

	vim.cmd.startinsert()

	return query_win, result_win
end

return M


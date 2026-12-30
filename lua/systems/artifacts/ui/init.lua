-- The controller that brings all UI components for Artifact Inspector together

local M = {}

local api = vim.api

local layout = require("systems.artifacts.ui.layout")
local navigation = require("systems.artifacts.ui.navigation")
local report = require("systems.artifacts.ui.report")
local picker = require("systems.artifacts.ui.picker")
local actions = require("systems.artifacts.actions")
local analysis = require("systems.artifacts.analysis")
local artifact = require("systems.artifacts.artifact")
local index = require("systems.artifacts.index")
local search = require("systems.artifacts.ui.search")
local tools = require("systems.artifacts.tools")


function M.open(item, reader, opts)
	local ui = layout.open()

	local closing = false
	local last_action

	local indexes = {}
	local cancel_load
	local ticket = 0

	local function cancel_index()
		ticket = ticket + 1

		if cancel_load then
			cancel_load()

			cancel_load = nil
		end
	end

	local s = require("systems.artifacts.session").new(
		item,
		reader,
		opts,
		function(state)
			if closing then
				return
			end

			local id = state.action
			    and state.action.id
			    or "preview"

			-- redraw navigation only when selected action changes
			if id ~= last_action then
				navigation.render(ui, state)
				last_action = id
			end

			report.render(ui, state)
		end
	)

	local function close()
		if closing then
			return
		end

		closing = true

		cancel_index()
		indexes = {}

		s.close()

		vim.schedule(function()
			layout.close(ui)
		end)
	end

	local function focus(win, buf)
		if layout.owns(win, buf) then
			api.nvim_set_current_win(win)
		end
	end

	local function remember_view()
		if layout.owns(ui.report_win, ui.report_buf) then
			s.remember_view(
				api.nvim_win_call(ui.report_win, function()
					return vim.fn.winsaveview()
				end)
			)
		end
	end

	local function move_history(delta)
		if closing then
			return
		end

		cancel_index()

		remember_view()

		local entry = s.move_history(delta)

		if not entry then
			return
		end

		focus(ui.report_win, ui.report_buf)

		if layout.owns(ui.report_win, ui.report_buf) then
			api.nvim_win_call(ui.report_win, function()
				if entry.view then
					vim.fn.winrestview(entry.view)
				else
					api.nvim_win_set_cursor(ui.report_win, { 1, 0 })
				end
			end)
		end
	end

	local function run(action, new_reader, input, context)
		if closing then
			return
		end

		cancel_index()

		remember_view()

		local old_item = s.item

		if not s.run(action, new_reader, input, context) then
			return
		end

		-- release old indexes after accepting a changed artifact
		if not artifact.same(old_item, s.item) then
			indexes = {}
		end

		if layout.owns(ui.report_win, ui.report_buf) then
			api.nvim_win_set_cursor(
				ui.report_win, { 1, 0 }
			)
		end

		focus(ui.report_win, ui.report_buf)
	end

	local function choose_reader()
		cancel_index()

		if not s.action then
			return
		end

		local generation = s.generation

		tools.choose(
			s.item,
			s.action.tool,
			opts or {},
			true,
			function(choice, err)
				if closing
				    or generation ~= s.generation then
					return
				end

				if choice then
					run(nil, choice)
				elseif err then
					vim.notify(err, vim.log.levels.WARN)
				end
			end,
			picker.select
		)
	end

	local function select_action(action)
		cancel_index()

		if not action then
			return
		end

		-- Operations that do not require user input.
		if not action.input then
			run(action)
			return
		end

		local generation = s.generation

		local prompts = {
			address = "ELF address (hex): ",
			section = "ELF section: ",
			symbol = "Raw ELF symbol: ",
			range = "Start stop (hex, stop exclusive): ",
			index = "ELF table index (decimal): ",
		}

		vim.ui.input({
			prompt =
			    (action.id == "mem_offset" and "File offset (hex): ")
			    or (action.id == "mem_bytes" and "File start stop (hex, stop exclusive): ")
			    or prompts[action.input],

			default = s.inputs[action.id]
			    or (action.input == "section" and ".text" or ""),
		}, function(value)
			if closing
			    or value == nil
			    or generation ~= s.generation then
				return
			end

			local normalized, err = actions.normalize(
				action,
				value
			)

			if err then
				vim.notify(err, vim.log.levels.WARN)
				return
			end

			run(action, nil, normalized)
		end)
	end

	local function open_actions()
		cancel_index()

		local generation = s.generation

		search.open(actions.list(s.item), {
			prompt = "Find inspection action",

			format_item = function(action)
				return action.group
				    .. " / "
				    .. action.name
				    .. " ["
				    .. action.tool
				    .. "]"
			end,

			search_text = function(action)
				return (
					action.group
					.. " "
					.. action.name
					.. " "
					.. action.tool
				):lower()
			end,
		}, function(action)
			if not closing and generation == s.generation then
				select_action(action)
			end
		end)
	end

	local function open_index(kind, section_filter)
		cancel_index()

		if not s.is_current() then
			vim.notify(
				"Artifact changed. Refresh before searching.",
				vim.log.levels.WARN
			)

			return
		end

		local item = s.item
		local generation = s.generation
		local request = ticket
		local origin = api.nvim_get_current_win()

		local reader, err = s.executables.readelf, nil

		if not reader then
			reader, err = tools.resolve(
				item,
				"readelf",
				opts or {}
			)
		end

		if not reader then
			vim.notify(err, vim.log.levels.WARN)
			return
		end

		local function valid()
			return not closing
			    and generation == s.generation
			    and request == ticket
		end

		local function show(rows)
			-- Do not steal focus from another editor window.
			if not valid()
			    or api.nvim_get_current_win() ~= origin then
				return
			end

			if section_filter then
				rows = vim.tbl_filter(function(row)
					return row.section == section_filter
				end, rows)
			end

			search.open(rows, {
				prompt =
				    "Find ELF " .. kind
				    .. (
					    section_filter
					    and (" in section " .. section_filter)
					    or ""
				    ),

				format_item = function(row)
					return index.label(kind, row)
				end,

				search_text = function(row)
					return row.search
				end,
			}, function(row)
				if not valid() or not s.is_current() then
					vim.notify(
						"Artifact or inspection changed. Search again.",
						vim.log.levels.WARN
					)

					return
				end

				local ctx
				local choices

				if kind == "symbols" then
					ctx = index.context(item, row)

					if ctx then
						choices = analysis.choices(ctx)
					end
				else
					ctx = {
						item = item,
						from = "section_index",
						symbol = row.name,
						address = row.address,
					}

					choices = index.section_choices(row)
				end

				if not choices or #choices == 0 then
					vim.notify(
						"No supported inspection for this entry",
						vim.log.levels.INFO
					)

					return
				end

				picker.select(choices, {
					prompt = "Analyze " .. row.name,

					format_item = function(choice)
						return choice.label
					end,
				}, function(choice)
					if not valid() or not s.is_current() then
						vim.notify(
							"Artifact or inspection changed. Search again.",
							vim.log.levels.WARN
						)

						return
					end

					local action = actions.by_id(
						item,
						choice.id
					)

					if action then
						run(
							action,
							nil,
							choice.input,
							ctx
						)
					end
				end)
			end)
		end

		-- Reuse the index only if artifact identity and
		-- the selected readelf implementation match.
		local cached = indexes[kind]

		if cached
		    and cached.reader == reader
		    and artifact.same(cached.item, item) then
			show(cached.rows)

			return
		end

		vim.notify("Indexing ELF " .. kind .. "...")

		cancel_load = index.load(
			item,
			kind,
			reader,
			function(rows, reason)
				if not valid() then
					return
				end

				cancel_load = nil

				if not rows then
					vim.notify(reason, vim.log.levels.WARN)
					return
				end

				indexes[kind] = {
					item = item,
					reader = reader,
					rows = rows,
				}

				show(rows)
			end
		)
	end



	-- shared mappings and lifecycle management
	for _, pair in ipairs({
		{ ui.nav_win,    ui.nav_buf },
		{ ui.report_win, ui.report_buf },
	}) do
		local win, buf = unpack(pair)

		api.nvim_create_autocmd("WinClosed", {
			pattern = tostring(win),
			once = true,
			callback = close,
		})

		api.nvim_create_autocmd("BufWipeout", {
			buffer = buf,
			once = true,
			callback = close,
		})

		vim.keymap.set("n", "q", function()
			close()
			layout.close(ui)
		end, {
			buffer = buf,
			desc = "Close artifact inspector",
		})

		vim.keymap.set("n", "r", function()
			run()
		end, {
			buffer = buf,
			desc = "Refresh inspection",
		})

		vim.keymap.set("n", "<C-o>", function()
			move_history(-1)
		end, {
			buffer = buf,
			silent = true,
			desc = "Previous inspection",
		})

		vim.keymap.set("n", "[h", function()
			move_history(-1)
		end, {
			buffer = buf,
			silent = true,
			desc = "Previous inspection",
		})

		vim.keymap.set("n", "]h", function()
			move_history(1)
		end, {
			buffer = buf,
			silent = true,
			desc = "Next inspection",
		})

		if s.action then
			vim.keymap.set("n", "t", choose_reader, {
				buffer = buf,
				desc = "Choose tool executable",
			})

			vim.keymap.set("n", "ga", open_actions, {
				buffer = buf,
				desc = "Search inspection actions",
			})

			vim.keymap.set("n", "gs", function()
				open_index("symbols")
			end, {
				buffer = buf,
				desc = "Search ELF symbols",
			})

			vim.keymap.set("n", "gS", function()
				open_index("sections")
			end, {
				buffer = buf,
				desc = "Search ELF sections",
			})

			vim.keymap.set("n", "gL", function()
				if s.action.id == "mem_section"
				    or s.action.id == "mem_symbols" then
					open_index("symbols", s.value)
				else
					vim.notify("Open a section details or symbols report first")
				end
			end, {
				buffer = buf,
				desc = "Search symbols in current section",
			})
		end
	end

	-- report-window mappings
	vim.keymap.set("n", "a", function()
		focus(ui.nav_win, ui.nav_buf)
	end, {
		buffer = ui.report_buf,
		desc = "Focus inspection actions",
	})

	vim.keymap.set("n", "<Tab>", function()
		focus(ui.nav_win, ui.nav_buf)
	end, {
		buffer = ui.report_buf,
		desc = "Focus inspection actions",
	})

	-- navigation-window mappings
	vim.keymap.set("n", "<Tab>", function()
		focus(ui.report_win, ui.report_buf)
	end, {
		buffer = ui.nav_buf,
		desc = "Focus inspection report",
	})

	vim.keymap.set("n", "<CR>", function()
		select_action(navigation.action_at(ui))
	end, {
		buffer = ui.nav_buf,
		desc = "Inspect selected action",
	})

	local function analyze_row()
		if not s.action
		    or s.state ~= "ready"
		    or not s.result
		    or s.result.stdout_error then
			return
		end

		local first = ui.output_first
		local last = ui.output_last

		-- ensure the report has valid output boundaries
		if type(first) ~= "number"
		    or type(last) ~= "number" then
			return
		end

		local row = api.nvim_win_get_cursor(ui.report_win)[1]

		-- only actual tool output rows are actionable
		if row < first or row > last then
			return
		end

		local line = api.nvim_buf_get_lines(ui.report_buf, row - 1, row, false)[1]

		if not line then
			return
		end

		-- prevent following old addresses after a rebuild
		if not s.is_current() then
			vim.notify(
				"Artifact changed. Refresh before following an output row.",
				vim.log.levels.WARN
			)

			return
		end

		-- Structured reports carry explicit row links.
		-- Do not parse their display text.
		if s.action.structured then
			local choice = s.result.links and s.result.links[row - first + 1]

			if choice then
				local action = actions.by_id(s.item, choice.id)

				if action then
					run(
						action, nil, choice.input,
						{ item = s.item, from = s.action.id, }
					)
				end
			end

			return
		end

		-- ET_EXEC and ET_DYN use linked address
		-- ET_REL may contain overlapping section-relative addresses
		if s.item.elf_type ~= 2
		    and s.item.elf_type ~= 3 then
			vim.notify(
				"Connected address analysis requires a linked ELF (EXEC or DYN)",
				vim.log.levels.WARN
			)

			return
		end

		-- follow a source location from addr2line
		if s.action.id == "addr2line" then
			local path, lnum = analysis.source(line)

			if not path then
				vim.notify(
					"No accessible absolute source location on this row",
					vim.log.levels.WARN
				)

				return
			end

			local ok, err = pcall(vim.cmd.tabedit, {
				args = { path },

				magic = {
					file = false,
					bar = false,
				},
			})

			if not ok then
				vim.notify(tostring(err), vim.log.levels.WARN)
				return
			end

			if lnum <= api.nvim_buf_line_count(0) then
				api.nvim_win_set_cursor(0, { lnum, 0 })
			else
				vim.notify(
					"Source line no longer exists in this file",
					vim.log.levels.WARN
				)
			end

			return
		end

		-- extract a symbol or address from the current action
		local ctx = analysis.selection(s.action, line)

		if not ctx then
			return
		end

		ctx.item = s.item

		local generation = s.generation

		picker.select(
			analysis.choices(ctx),
			{
				prompt =
				    "Analyze " .. (ctx.symbol or ctx.address),

				format_item = function(choice)
					return choice.label
				end,
			},
			function(choice)
				if closing or generation ~= s.generation then
					return
				end

				local action = actions.by_id(s.item, choice.id)

				if action then
					run(action, nil, choice.input, ctx)
				end
			end
		)
	end

	vim.keymap.set("n", "<CR>", analyze_row, {
		buffer = ui.report_buf,
		desc = "Analyze output row or open source",
	})

	-- automatically run the initial inspection
	s.run()

	return ui.report_buf
end

return M

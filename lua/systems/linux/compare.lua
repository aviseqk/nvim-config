-- Module for a tool that reports differences between two build's kernel config

local M = {}

local api = vim.api

local base = require("systems.inspector")
local read = require("systems.linux.config").read

local function warn(msg)
	vim.notify(msg, vim.log.levels.WARN)
end


-- discover registered profiles belonging to the current linux project
-- so as to deliberately avoid resolving to the current active build profile
local function profiles()
	local ctx, err = require("systems.context").get(0)

	if not ctx then
		return nil, err
	end

	local ws = ctx.workspace

	if not ws then
		return nil, ctx.workspace_error or "No workspace"
	end

	local inv = require("systems.inventory")

	local projects, why = inv.list(ws)

	if not projects then
		return nil, why
	end

	local project = inv.find(projects, ctx.file)

	if not project or project.kind ~= "linux" then
		return nil, "Run from a Linux source buffer"
	end

	local all, reason = require("systems.profiles").list(ws, projects)

	if not all then
		return nil, reason
	end

	local items = {}

	for _, p in ipairs(all) do
		if p.project_id == project.id then
			items[#items + 1] = p
		end
	end

	table.sort(items, function(a, b)
		return a.id < b.id
	end)

	if #items < 2 then
		return nil, "This Linux project needs two profiles"
	end

	return items
end

-- compare configuration symbols independent of file ordering
function M.diff(a, b)
	local rows = {}

	local function add(name, left, right)
		rows[#rows + 1] = {
			name,
			left or "<absent>",
			right or "<absent>",
		}
	end

	for name, x in pairs(a.by_name) do
		local y = b.by_name[name]

		if not y or x.value ~= y.value then
			add(name, x.value, y and y.value)
		end
	end

	for name, y in pairs(b.by_name) do
		if not a.by_name[name] then
			add(name, nil, y.value)
		end
	end

	table.sort(rows, function(x, y)
		return x[1] < y[1]
	end)

	return rows
end

-- launch a dedicated comparison session
local function open(left, right)
	if left.id == right.id then
		return warn("Choose two different profiles")
	end

	local buf

	local function draw()
		local a, err = read({
			build = left.build_dir,
		})

		local b, why = read({
			build = right.build_dir,
		})

		if not a or not b then
			local msg = not a
				and (left.id .. ": " .. err)
				or (right.id .. ": " .. why)

			if buf then
				base.write(buf, {
					msg, "Press r to retry",
				})
			end

			return warn(msg)
		end

		-- two profile IDs may refer to the same physical file
		if vim.uv.fs_realpath(a.path) == vim.uv.fs_realpath(b.path) then
			if buf then
				base.write(buf, {
					"Same .config on both sides",
				})
			end

			return warn("Both profiles resolve to the same .config")
		end

		local rows = M.diff(a, b)

		local lines = {
			"  A  " .. left.id .. "    " .. a.path,
			"  B  " .. right.id .. "    " .. b.path,
			"",

			(
				"  %d differences    n = explicitly off    <absent> = no entry"
			):format(#rows),

			"",
		}

		for _, row in ipairs(rows) do
			lines[#lines + 1] = (
				"  %-44s  A: %s    B: %s"
			):format(unpack(row))
		end

		if not buf then
			vim.cmd("tab split")

			buf = base.buffer("linuxconfigdiff")

			api.nvim_win_set_buf(0, buf)

			base.configure(api.nvim_get_current_win())

			vim.wo.wrap = true
			vim.wo.winbar = " Linux Config Diff    Ctrl-f Find    x Swap    r Reload    q Close"

		end

		base.write(buf, lines)

		api.nvim_win_set_cursor(0, {
			#rows > 0 and 6 or 1, 0,
		})
	end

	draw()

	if not buf then
		return
	end

	local opts = { buffer = buf, }

	vim.keymap.set("n", "r", draw, opts)

	vim.keymap.set("n", "x", function()
		left, right = right, left
		draw()
	end, opts)

	vim.keymap.set("n", "q", "<cmd>close<CR>", opts)

	vim.keymap.set("n", "<C-f>", function()
		local ok, t = pcall(
			require,
			"telescope.builtin"
		)
		if ok then
			t.current_buffer_fuzzy_find({ previewer = false, })
		else
			vim.notify("Use / to search")
		end
	end, opts)
end

-- Command entry point
function M.run(args)
	local items, err = profiles()

	if not items then
		return warn(err)
	end

	-- explicit profile IDs
	if #args > 0 then
		local ids = {}

		for _, p in ipairs(items) do
			ids[p.id] = p
		end

		if #args ~= 2
			or not ids[args[1]]
			or not ids[args[2]]
		then
			return warn("Use :LinuxConfigDiff or :LinuxConfigDiff <id-A> <id-B>")
		end

		return open(ids[args[1]], ids[args[2]])

	end

	-- interactive profile selection
	local function pick(label, choices, callback)
		vim.ui.select(choices, {
			prompt = label,

			format_item = function(p)
				return p.id .. "   " .. p.build_dir
			end,
		}, callback)
	end

	pick("Reference profile (A)", items, function(a)
		if not a then
			return
		end

		local rest = vim.tbl_filter(function(p)
			return p.id ~= a.id
		end, items)

		pick("Comparison profile (B)", rest, function(b)
			if b then
				open(a, b)
			end
		end)
	end)
end

return M

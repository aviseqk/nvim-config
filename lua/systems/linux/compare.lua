-- Module for a tool that reports differences between two build's kernel config

local M = {}

local api = vim.api

local base = require("systems.inspector")
local read = require("systems.linux.config").read_path

local function warn(msg)
	vim.notify(msg, vim.log.levels.WARN)
end


-- discover registered profiles only when a profile-based operation needs them.
local function profiles(source)
	local ctx, err = require("systems.context").get(source or 0)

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

-- Derive a descriptive label for an external configuration
-- Common build output directories provide useful path boundaries
local function external_name(path, peer)
	if vim.fs.basename(path) ~= ".config" then
		return vim.fs.basename(path)
	end

	local function parts(p)
		return vim.split(
			vim.fs.dirname(p),
			"/",
			{
				plain = true,
				trimempty = true,
			}
		)
	end

	local a, b = parts(path), parts(peer)

	if #a == 0 then
		return "/"
	end

	local i = 1

	while i < #a and a[i] == b[i] do
		i = i + 1
	end

	return table.concat(
		a,
		"/",
		math.max(i, #a - 3)
	)
end

-- Normalize an external file or build directory
local function file(path, id)
	if path:sub(1, 2) == "~/" then
		path = vim.env.HOME .. path:sub(2)
	end

	path = vim.fn.fnamemodify(path, ":p")

	if vim.fn.isdirectory(path) == 1 then
		path = vim.fs.joinpath(path, ".config")
	end

	local name = vim.fs.basename(path)

	return {
		path = path,
		label = id,
	}
end

-- convert a registered profile into a comparison input
local function profile(p)
	return file(
		vim.fs.joinpath(p.build_dir, ".config"),
		p.id
	)
end

-- launch a dedicated comparison session
local function open(a, b)
	a.label = a.label or external_name(a.path, b.path)
	b.label = b.label or external_name(b.path, a.path)

	local buf
	local names = {}

	local function draw()
		local old = names[vim.fn.line(".")]

		local function fail(msg)
			if buf then
				base.write(buf, {
					msg, "Press r to retry",
				})
			end

			warn(msg)
		end

		local x, err = read(a.path)
		if not x then
			return fail(err)
		end

		local y, why = read(b.path)
		if not y then
			return fail(why)
		end

		-- two profile IDs may refer to the same physical file
		if vim.uv.fs_realpath(a.path) == vim.uv.fs_realpath(b.path) then
			return fail("Choose two different configuration files")
		end

		local rows = M.diff(x, y)

		local lines = {
			"  A  " .. a.label .. "    " .. a.path,
			"  B  " .. b.label .. "    " .. b.path,
			"",

			(
				"  %d differences    n = explicitly off    <absent> = no entry"
			):format(#rows),

			"",
		}

		names = {}

		local pos = #rows > 0 and 6 or 1

		for _, row in ipairs(rows) do
			lines[#lines + 1] = (
				"  %-44s  A: %s    B: %s"
			):format(unpack(row))

			names[#lines] = row[1]

			if row[1] == old then
				pos = #lines
			end
		end

		if not buf then
			vim.cmd("tab split")

			buf = base.buffer("linuxconfigdiff")

			api.nvim_win_set_buf(0, buf)

			base.configure(api.nvim_get_current_win())

			vim.wo.wrap = true
		end

		base.write(buf, lines)

		api.nvim_win_set_cursor(0, { pos, 0, })
	end

	local win

	-- to persist A/B identities to remain visible when scrolling
	-- preserving comparison identities while adapting to window width.
	local function bar()
		if not api.nvim_win_is_valid(win)
		    or api.nvim_win_get_buf(win) ~= buf
		then
			return
		end

		local x, y = a.label, b.label

		-- Disambiguate identical labels using their paths.
		if x == y then
			local left = vim.split(a.path, "/", {
				plain = true,
			})

			local right = vim.split(b.path, "/", {
				plain = true,
			})

			local i = 1

			while left[i] and left[i] == right[i] do
				i = i + 1
			end

			x = left[i] .. "/…/" .. x
			y = right[i] .. "/…/" .. y
		end

		local width = api.nvim_win_get_width(win)

		local function cells(s)
			return vim.fn.strdisplaywidth(s)
		end

		-- Preserve both ends of a long identity.
		local function fit(s, budget)
			if cells(s) <= budget then
				return s
			end

			local n = math.floor((budget - 1) / 2)
			local size = vim.fn.strchars(s)

			while n > 0 do
				local text =
				    vim.fn.strcharpart(s, 0, n)
				    .. "…"
				    .. vim.fn.strcharpart(s, size - n)

				if cells(text) <= budget then
					return text
				end

				n = n - 1
			end

			return "…"
		end

		-- Allocate available width between the two identities.
		local room = math.max(8, width - 12)
		local half = math.floor(room / 2)

		local l = fit(
			x,
			room - math.min(half, cells(y))
		)

		local r = fit(
			y,
			room - math.min(half, cells(x))
		)

		-- Truncation may conceal the distinguishing component.
		if l == r and x ~= y then
			local i = 0

			while vim.fn.strcharpart(x, i, 1)
				== vim.fn.strcharpart(y, i, 1)
			do
				i = i + 1
			end

			l = fit(
				"…" .. vim.fn.strcharpart(x, i),
				half
			)

			r = fit(
				"…" .. vim.fn.strcharpart(y, i),
				half
			)
		end

		local title =
		    " A: " .. l
		    .. "    B: " .. r

		local help =
		" Config Diff   Ctrl-f Find   x Swap   r Reload   q Close "

		if cells(title .. help) >= width then
			help = " x Swap   r Reload   q Close "
		end

		if cells(title .. help) >= width then
			help = ""
		end

		-- Escape user-provided paths for winbar formatting.
		vim.wo[win][0].winbar =
		    title:gsub("%%", "%%%%")
		    .. "%="
		    .. help
	end

	draw()

	if not buf then
		return
	end

	win = api.nvim_get_current_win()

	bar()

	api.nvim_create_autocmd("WinResized", {
		buffer = buf,
		callback = bar,
		desc = "Refresh Linux configuration comparison identities",
	})

	local opts = { buffer = buf, }

	vim.keymap.set("n", "r", draw, opts)

	vim.keymap.set("n", "x", function()
		a, b = b, a

		draw()
		bar()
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

-- interactive profile selection
local function pick(label, choices, callback)
	vim.ui.select(choices, {
		prompt = label,

		format_item = function(p)
			return p.id .. "   " .. p.build_dir
		end,
	}, callback)
end

-- Standalone Command entry point
function M.run(args, source)
	if #args > 0 then
		if #args ~= 2 then
			return warn("Supply two profiles or paths")
		end

		local items

		local function resolve(arg)
			-- explicit paths need no workspace directory
			if arg:match("^[/~.]") then
				return file(arg)
			end

			local err

			if not items then
				items, err = profiles(source)
			end

			if not items then
				return nil, err
			end

			for _, p in ipairs(items) do
				if p.id == arg then
					return profile(p)
				end
			end

			return nil,
			    "Unknown profile: "
			    .. arg
			    .. " (use ./ for relative files)"
		end

		local a, err = resolve(args[1])

		if not a then
			return warn(err)
		end

		local b, why = resolve(args[2])

		if not b then
			return warn(why)
		end

		return open(a, b)
	end

	-- retaining the original interactive profile picker
	local items, err = profiles(source)

	if not items then
		return warn(err)
	end

	if #items < 2 then
		return warn("Supply two profiles or a profile and a path")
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
				open(profile(a), profile(b))
			end
		end)
	end)
end

-- contextual entrypoint from the Linux Inspector's Config page of the report
function M.from_config(source, d)
	if not d.build then
		return M.run({}, source)
	end

	local items, err = profiles(source)

	if not items then
		return warn(err)
	end

	local a = profile({
		id = d.profile,
		build_dir = d.build,
	})

	local choices = vim.tbl_filter(function(p)
		return p.id ~= d.profile
	end, items)

	choices[#choices + 1] = {
		id = "External file or build directory",
		build_dir = "",
	}

	pick(
		"Compare " .. d.profile .. " against",
		choices,
		function(b)
			if not b then
				return
			end

			if b.build_dir ~= "" then
				return open(a, profile(b))
			end

			vim.ui.input({
				prompt = "Reference path: ",
				completion = "file",
			}, function(path)
				if path and path ~= "" then
					open(a, file(path))
				end
			end)
		end
	)
end

return M

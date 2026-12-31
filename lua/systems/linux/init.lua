local M = {}

local context = require("systems.linux.context")

function M.open()
	local source = vim.api.nvim_get_current_buf()

	local data, err = context.collect(source)

	if not data then
		return vim.notify(err, vim.log.levels.WARN)
	end

	vim.cmd("botright new")

	local buf = vim.api.nvim_get_current_buf()

	local bo = vim.bo[buf]

	bo.buftype = "nofile"
	bo.bufhidden = "wipe"
	bo.buflisted = false
	bo.swapfile = false

	local links = {}

	local function render(d)
		links = {}

		local lines = {
			"LINUX CONTEXT    Enter/s horizontal    v vertical    y path    r refresh    q close",
			"Source: " .. d.root,
			"File: " .. d.source,
			"Profile: " .. (d.profile or "-")
			.. " (" .. d.selection .. ")",
		}

		local function put(label, value)
			if value then
				table.insert(lines, label .. ": " .. value)
			end
		end

		put("Build", d.build)

		local m = d.identity or {}

		put("Architecture", m.arch)
		put("UTS_MACHINE", m.machine)
		put("kernel.release", m.release)
		put("UTS_RELEASE", m.uts)
		put("Configured compiler", m.compiler_at_config_time)
		put("Recorded toolchain", m.compiler)

		local section

		for _, row in ipairs(d.rows) do
			if section ~= row.section then
				section = row.section

				table.insert(lines, section)
			end

			local state = row.binary
				and row.state == "file"
				and "binary" or row.state

			table.insert(lines, ("  %-11s %s"):format(state, row.name))

			links[#lines] = row
		end

		bo.modifiable = true

		vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)

		bo.modifiable = false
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

			render(data)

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

	for _, key in ipairs({
		"<CR>", "s", "v", "y", "r",
	}) do
		vim.keymap.set("n", key, function()
			action(key)
		end, {
			buffer = buf,
		})
	end

	vim.keymap.set("n", "q", "<cmd>close<CR>", {
		buffer = buf,
	})

	render(data)

	vim.api.nvim_win_set_cursor(0, { 1, 0 })
end

return M

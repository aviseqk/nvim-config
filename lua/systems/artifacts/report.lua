local M = {}
local api = vim.api

local actions = require("systems.artifacts.actions")
local artifact = require("systems.artifacts.artifact")
local runner = require("systems.artifacts.runner")

local function preview(item)
	local lines = {
		item.format == "archive" and "Archive" or "Unrecognized format (possibly raw data)",
		"Byte preview only. Architecture and load address unknown.",
		"",
	}

	for i = 1, #item.bytes, 16 do
		local chunk = item.bytes:sub(i, i + 15)
		local hex = chunk:gsub(".", function(c)
			return ("%02x "):format(c:byte())
		end)

		lines[#lines + 1] = (
			"%08x  %-48s |%s|"
		):format(
			i - 1,
			hex,
			(chunk:gsub("[^ -~]", "."))
		)
	end
	return lines
end

local function append_text(lines, output)
	if output and output ~= "" then
		vim.list_extend(lines, vim.split(output, "\n", { plain = true, trimempty = true }))
	end
end

function M.open(item, reader)
	local buf = api.nvim_create_buf(false, true)

	local bo = vim.bo[buf]

	bo.bufhidden = "wipe"
	bo.modeline = false
	bo.filetype = "artifactinspect"
	bo.modifiable = false

	local win = api.nvim_open_win(buf, true, { split = "below" })
	vim.wo[win][0].wrap = false
	vim.wo[win][0].spell = false
	vim.wo[win][0].foldmethod = "manual"

	-- Each report now has an independent action and process state
	local selected = actions.list(item)[1]

	local job
	local generation = 0

	local function cancel()
		generation = generation + 1
		if job and not job:is_closing() then
			job:close()
		end
		job = nil
	end

	local function render(lines)
		bo.modifiable = true

		api.nvim_buf_set_lines(buf, 0, -1, false, lines)
		bo.modified = false
		bo.modifiable = false
	end

	local function run(current)
		cancel()

		local request = generation
		local lines = {
			"ARTIFACT INSPECTOR",
			"File: " .. current.path,
			"Size: " .. current.size .. " bytes",
		}

		-- Non-ELF artifacts currently receive only a byte preview
		if not selected then
			vim.list_extend(lines, preview(current))
			render(lines)
			return
		end

		lines[#lines + 1] = ("Format: %s / %s / %s-endian"):format(
			current.class, current.machine, current.endian
		)

		lines[#lines + 1] = "Reader: " .. reader
		lines[#lines + 1] = "Action: " .. selected.name
		lines[#lines + 1] = "Arguments: " .. table.concat(selected.args, " ")
		lines[#lines + 1] = "Keys: a = actions | r = refresh | q = close"

		local status = #lines + 1
		lines[status] = "Reading " .. selected.name .. "..."
		render(lines)

		local argv = actions.argv(selected, current, reader)

		local err
		job, err = runner.run(argv, function(result)

			-- ignore callbacks belonging to an older request
			if request ~= generation or not api.nvim_buf_is_valid(buf) then
				return
			end

			job = nil
			lines[status] = ("Exit: %d  Signal: %d"):format(result.code, result.signal)

			if result.code == 124 then
				lines[#lines + 1] = "Reader timed out; output maybe incomplete."
			elseif result.code ~= 0 or result.signal ~= 0 then
				lines[#lines + 1] = "Reader failed; output maybe incomplete."
			end

			if result.stdout_truncated then
				lines[#lines + 1] = "Output truncated (1MiB or 20,000 lines maximum)."
			end

			if result.stderr_truncated then
				lines[#lines + 1] = "Diagnostics truncated (64KiB or 2,000 lines maximum)."
			end

			if result.stdout_error or result.stderr_error then
				lines[#lines + 1] = "Output read error; output maybe incomplete."

				append_text(lines, result.stdout_error)
				append_text(lines, result.stderr_error)
			end

			lines[#lines + 1] = ""

			append_text(lines, result.stdout)

			if result.stderr and result.stderr ~= "" then
				lines[#lines + 1] = "Reader diagnostics:"
				append_text(lines, result.stderr)
			elseif result.stdout == "" then
				lines[#lines + 1] = "(No output from reader)"
			end

			render(lines)
		end)

		if not job then
			lines[#lines + 1] = "Failed to start reader"
			append_text(lines, err)
			render(lines)
		end
	end

	-- Revalidate the artifact after a build or before changing actions
	local function refresh(action)
		local updated, err = artifact.identify(item.path)

		if not updated or updated.format ~= item.format then
			vim.notify(
				err or "Artifact format changed. Reopen with :ArtifactInspect.",
				vim.log.levels.WARN
			)
			return
		end

		item = updated
		selected = action or selected

		run(item)

		if api.nvim_win_is_valid(win)
			and api.nvim_win_get_buf(win) == buf
		then
			api.nvim_win_set_cursor(win, { 1, 0 })
		end
	end

	api.nvim_create_autocmd("BufWipeout", {
		buffer = buf,
		once = true,
		callback = cancel
	})

	vim.keymap.set("n", "q", "<cmd>close<CR>", {
		buffer = buf,
		desc = "Close artifact report"
	})

	vim.keymap.set("n", "r", function()
		refresh()
	end, {
		buffer = buf,
		desc = "Refresh artifact report",
	})

	if selected then
		vim.keymap.set("n", "a", function()

			vim.ui.select(actions.list(item), {
				prompt = "Artifact inspection action",

				format_item = function(action)
					return action.name .. " (" .. table.concat(action.args, " ") .. ")"
				end,

			}, function(action)
				if action and api.nvim_buf_is_valid(buf) then
					refresh(action)
				end
			end)

		end, {
			buffer = buf,
			desc = "Choose artifact inspection action",
		})
	end

	run(item)

	return buf
end

return M

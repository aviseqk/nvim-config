-- This module receives the current inspection state and converts it
-- into a searchable, read-only Neovim buffer

local M = {}

local api = vim.api

local layout = require("systems.artifacts.ui.layout")

local ns = api.nvim_create_namespace("ArtifactReport")

local function append(lines, output)
	if output and output ~= "" then
		vim.list_extend(
			lines,
			vim.split(output, "\n", {
				plain = true,
				trimempty = true,
			})
		)
	end
end

function M.render(ui, s)
	local item = s.item

	ui.output_first, ui.output_last = nil, nil

	local lines = {
		"ARTIFACT INSPECTOR",
		"File: " .. item.path,
		"Size: " .. item.size .. " bytes",
	}

	lines[#lines + 1] = ("History: %d/%d%s"):format(
		s.history.index,
		#s.history.entries,
		s.pending_history and " (running)" or ""
	)

	lines[#lines + 1] = "History keys: Ctrl-o / [h = back / ]h = forward"

	-- Raw binary and archive preview
	if not s.action then
		lines[#lines + 1] =
		    item.format == "archive"
		    and "Archive"
		    or "Unrecognized format (possibly raw data)"

		lines[#lines + 1] = "Byte preview only. Architecture and load address unknown"

		lines[#lines + 1] = ""

		for i = 1, #item.bytes, 16 do
			local chunk = item.bytes:sub(i, i + 15)

			local hex = chunk:gsub(".", function(c)
				return ("%02x "):format(c:byte())
			end)

			lines[#lines + 1] =
			    ("%08x  %-48s |%s|"):format(
				    i - 1,
				    hex,
				    (chunk:gsub("[^ -~]", "."))
			    )
		end
	else
		lines[#lines + 1] =
		    ("Format: %s / %s / %s-endian"):format(
			    item.class,
			    item.machine,
			    item.endian
		    )

		lines[#lines + 1] = "Tool: " .. s.action.tool

		lines[#lines + 1] =
		    "Reader: " .. (s.reader or "Unavailable")

		lines[#lines + 1] = "Action: " .. s.action.name

		lines[#lines + 1] =
		    s.action.structured
		    and "Analysis: ELF metadata / bounded file reads"
		    or (
			    "Arguments: "
			    .. table.concat(s.action.args, " ")
		    )

		if s.value then
			lines[#lines + 1] = "Input: " .. s.value

			if s.argv then
				lines[#lines + 1] =
				    "Command: "
				    .. table.concat(vim.tbl_map(vim.fn.shellescape, s.argv), " ")
			end
		end

		if s.context then
			lines[#lines + 1] =
			    "From: " .. s.context.from
			    .. " | "
			    .. (s.context.symbol or "linked report")
			    .. (
				    s.context.address
				    and (" @ " .. s.context.address)
				    or ""
			    )
		end

		lines[#lines + 1] =
		"Keys: a = actions | Tab = switch pane | t = reader | r = refresh | q = close"

		lines[#lines + 1] =
		    s.action.structured
		    and "Enter: follow linked output row"
		    or "Enter: analyze selected output row / open source"

		lines[#lines + 1] = "Search: ga = actions | gs = symbols | gS = sections"

		local result = s.result

		if s.state == "running" then
			lines[#lines + 1] = "Reading " .. s.action.name .. "..."
		elseif s.error then
			lines[#lines + 1] =
			    s.reader and "Inspection failed"
			    or "Tool unavailable"

			append(lines, s.error)
		elseif result then
			lines[#lines + 1] =
			    (
				    s.action.structured
				    and "Exit: %d   Signal: %d (computed report)"
				    or "Exit: %d   Signal: %d"
			    ):format(
				    result.code,
				    result.signal
			    )

			if result.code == 124 then
				lines[#lines + 1] = "Reader timed out; output may be incomplete"
			elseif result.code ~= 0 or result.signal ~= 0 then
				lines[#lines + 1] = "Reader failed; output may be incomplete."
			end

			if result.stdout_truncated then
				lines[#lines + 1] = "Output truncated (1 MiB or 20,000 lines maximum)."
			end

			if result.stderr_truncated then
				lines[#lines + 1] = "Diagnostics truncated (64KiB or 2,000 lines maximum)."
			end

			if result.stdout_error or result.stderr_error then
				lines[#lines + 1] = "Output read error; output maybe incomplete."

				append(lines, result.stdout_error)
				append(lines, result.stderr_error)
			end

			lines[#lines + 1] = ""

			ui.output_first = #lines + 1

			append(lines, result.stdout)

			ui.output_last = #lines

			-- a truncated last row maybe incomplete
			if result.stdout_truncated
			    and result.stdout:sub(-1) ~= "\n" then
				ui.output_last = ui.output_last - 1
			end

			if result.stderr and result.stderr ~= "" then
				lines[#lines + 1] = "Reader diagnostics:"
				append(lines, result.stderr)
			elseif result.stdout == "" then
				lines[#lines + 1] = "(No output from reader)"
			end
		end
	end

	layout.write(ui.report_buf, lines)

	-- theme-aware report highlighting
	api.nvim_buf_clear_namespace(
		ui.report_buf,
		ns, 0, -1
	)

	if ui.output_first
	    and s.result
	    and s.result.links then
		for row in pairs(s.result.links) do
			local nr =
			    ui.output_first + row - 1

			api.nvim_buf_set_extmark(
				ui.report_buf,
				ns,
				nr - 1,
				0,
				{
					end_col = #lines[nr],
					hl_group = "Underlined",
				}
			)
		end
	end

	for i = 1, math.min(#lines, 16) do
		local line = lines[i]
		local group

		if i == 1 then
			group = "Title"
		elseif line:match("^Exit:") then
			group = s.state == "ready"
			    and "DiagnosticOk"
			    or "DiagnosticError"
		elseif line:match("^Reading ") then
			group = "DiagnosticInfo"
		elseif line:match("^Output truncated")
		    or line:match("^Reader timed out") then
			group = "DiagnosticWarn"
		elseif line:match("^Inspection failed")
		    or line:match("^Reader failed")
		    or line == "Tool unavailable" then
			group = "DiagnosticError"
		elseif line:match("^Keys:") then
			group = "Comment"
		end

		if group then
			api.nvim_buf_set_extmark(
				ui.report_buf,
				ns, i - 1, 0,
				{
					end_col = #line,
					hl_group = group,
				}
			)
		end
	end
end

return M

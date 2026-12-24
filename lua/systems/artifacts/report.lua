local M = {}
local api = vim.api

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
		lines[#lines + 1] = ("%08x  %-48s |%s|"):format(i - 1, hex, (chunk:gsub("[^ -~]", ".")))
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


	local job
	local generation = 0
	local function cancel()
		generation = generation + 1
		if job and not job:is_closing() then
			job:kill(15)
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
		if current.format ~= "elf" then
			vim.list_extend(lines, preview(current))
			render(lines)
			return
		end

		lines[#lines + 1] = ("Format: %s / %s / %s-endian"):format(
			current.class, current.machine, current.endian
		)
		lines[#lines + 1] = "Reader: " .. reader
		lines[#lines + 1] = "Arguments: -h"
		lines[#lines + 1] = "Reading ELF header..."
		render(lines)

		local err
		job, err = require("systems.artifacts.runner").run({ reader, "-h", current.path }, function(result)
			if request ~= generation or not api.nvim_buf_is_valid(buf) then
				return
			end
			job = nil
			lines[#lines] = ("Exit: %d  Signal: %d"):format(result.code, result.signal)
			lines[#lines + 1] = ""
			append_text(lines, result.stdout)
			if result.stderr and result.stderr ~= "" then
				lines[#lines + 1] = "Reader diagnostics"
				append_text(lines, result.stderr)
			end
			render(lines)
		end)

		if not job then
			lines[#lines + 1] = "Failed to start reader"
			append_text(lines, err)
			render(lines)
		end
	end

	api.nvim_create_autocmd("BufWipeout", { buffer = buf, once = true, callback = cancel })
	vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = buf, desc = "Close artifact report" })
	vim.keymap.set("n", "r", function()
		local updated, err = require("systems.artifacts.artifact").identify(item.path)
		if not updated or updated.format ~= item.format then
			vim.notify(err or "Artifact format changed. Reopen with :ArtifactInspect.", vim.log.levels.WARN)
			return
		end
		run(updated)
	end, { buffer = buf, desc = "Refresh artifact report" })
	run(item)

	return buf
end

return M

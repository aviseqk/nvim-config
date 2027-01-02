-- This is the generic compilation module, for all projects that uses clangd's compilation database, linux incl.

local M = {}

-- summarize the output of a separate clangd --check process (never execute compl commands from the database)
function M.summary(profile, output)
	local db
	local kind
	local dir

	local errors = {}
	local total = 0

	for line in output:gmatch("[^\r\n]+") do
		db = db
			or line:match("Loaded compilation database from (.+)$")

		if line:find("Compile command inferred from ", 1, true) then
			kind = "inferred"

		elseif line:find("Generic fallback command", 1, true) then
			kind = "fallback"

		elseif line:find("Compile command from CDB is:", 1, true) then
			kind = "database command"
		end

		dir = dir or line:match("command.- is: %[(.-)%] ")

		-- limit diagnostic output in the command report
		if line:match("^E%[") then
			total = total + 1

			if total <= 6 then
				errors[total] = line:sub(1, 240)
			end
		end
	end

	local lines = {
		"Profile at launch: "
			.. (profile and profile.id or "none"),

		"Check loaded: " .. (db or "unknown"),

		"Command: " .. (kind or "unknown"),

		"Compile directory: " .. (dir or "unknown"),
	}

	if profile then
		local path = vim.fs.joinpath(profile.build_dir, "compile_commands.json")

		lines[#lines + 1] = "Expected: " .. path

		local real = vim.uv.fs_realpath(path)

		local status = "UNKNOWN: no confirmed database path"

		if not real or vim.fn.filereadable(path) ~= 1 then
			status = "WARNING: selected database unavailable"

		elseif db and vim.uv.fs_realpath(db) then
			status = real == vim.uv.fs_realpath(db)
				and "Database path matches"
				or "WARNING: different database loaded"
		end

		lines[#lines + 1] = status
	end

	lines[#lines + 1] = (
		"Error log lines: %d (first six shown)"
	):format(total)

	vim.list_extend(lines, errors)

	return lines
end

return M

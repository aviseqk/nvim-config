local M = {}

-- Capture only a bounded prefix of each stream
-- Continue draining after reaching the limit so the
-- child's output pipe does not block
local function capture(max_bytes, max_lines)
	local chunks = {}

	local remaining_bytes = max_bytes
	local remaining_lines = max_lines

	local truncated = false
	local read_error

	local function receive(err, data)
		if err then
			read_error = tostring(err)
		end

		if not data or data == "" then
			return
		end

		if truncated
			or remaining_lines == 0
			or remaining_bytes == 0
		then
			truncated = true
			return
		end

		local keep = data:sub(1, remaining_bytes)

		local pos = 1

		while remaining_lines > 0 do
			local newline = keep:find("\n", pos, true)

			if not newline then
				break
			end

			remaining_lines = remaining_lines - 1
			pos = newline + 1

			if remaining_lines == 0 then
				keep = keep:sub(1, newline)
			end
		end

		chunks[#chunks + 1] = keep
		remaining_bytes = remaining_bytes - #keep
		truncated = #keep < #data
	end

	local function finish()
		return table.concat(chunks):gsub("\r\n", "\n"), truncated, read_error
	end

	return receive, finish
end

function M.run(argv, on_exit, opts)
	opts = opts or {}

	local stdout, finish_stdout = capture(
		opts.stdout_bytes or (1024 * 1024),
		opts.stdout_lines or 20000
	)

	local stderr, finish_stderr = capture(
		opts.stderr_bytes or (64 * 1024),
		opts.stderr_lines or 2000
	)

	local ok, job = pcall(vim.system, argv, {
		timeout = opts.timeout or 10000,

		stdout = stdout,
		stderr = stderr,

		env = { LC_ALL = "C", DEBUGINFOD_URLS = "" },
	}, vim.schedule_wrap(function(result)

		result.stdout,
		result.stdout_truncated,
		result.stdout_error = finish_stdout()

		result.stderr,
		result.stderr_truncated,
		result.stderr_error = finish_stderr()

		on_exit(result)
	end))

	if not ok then
		return nil, tostring(job)
	end

	return job
end

return M

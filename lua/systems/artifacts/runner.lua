local M = {}

-- for small text reports only, bulk and big disassembly show will need a streaming consumer [plenary i.g]
function M.run(argv, on_exit)
	local ok, job = pcall(vim.system, argv, {
		text = true,
		timeout = 10000,
		env = { LC_ALL = "C", DEBUGINFOD_URLS = "" },
	}, vim.schedule_wrap(on_exit))

	if not ok then
		return nil, tostring(job)
	end

	return job
end

return M

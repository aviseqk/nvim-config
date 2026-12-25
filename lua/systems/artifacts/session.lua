-- State-management layer of the inspector

local M = {}

local actions = require("systems.artifacts.actions")
local artifact = require("systems.artifacts.artifact")
local runner = require("systems.artifacts.runner")

function M.new(item, reader, on_update)
	local s = {
		item = item,
		reader = reader,
		action = actions.list(item)[1],
		state = "idle",
		generation = 0,
	}

	local function cancel()
		s.generation = s.generation + 1

		if s.job and not s.job:is_closing() then
			s.job:close()
		end

		s.job = nil
	end

	function s.close()
		s.closed = true
		cancel()
	end

	function s.run(action, new_reader)
		if s.closed then
			return
		end

		-- reinspect the artifact incase it has been rebuilt
		local updated, err = artifact.identify(s.item.path)

		if not updated or updated.format ~= s.item.format then
			vim.notify(
				err or "Artifact format changed. Reopen the inspector.",
				vim.log.levels.WARN
			)
			return
		end

		cancel()

		s.item = updated
		s.action = action or s.action
		s.reader = new_reader or s.reader
		s.result, s.error = nil, nil

		-- Non-ELF artifacts currently provide a byte preview
		if not s.action then
			s.state = "ready"
			on_update(s)
			return
		end

		s.state = "running"
		on_update(s)

		local request = s.generation

		local argv = actions.argv(
			s.action, s.item, s.reader
		)

		s.job, err = runner.run(argv, function(result)
			-- Ignore results from closed or superseded requests
			if s.closed or request ~= s.generation then
				return
			end

			s.job = nil
			s.result = result

			s.state = result.code == 0 and result.signal == 0 and "ready" or "error"

			on_update(s)
		end)

		if not s.job then
			s.state = "error"
			s.error = err
			on_update(s)
		end
	end

	return s
end

return M

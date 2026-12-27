-- State-management layer of the inspector
-- it stores the selected action,
-- executable associated with each family,
-- previously supplied action parameters,
-- constructed argument vector, the active subprocess and its result

-- INFO: the selections in this state value are session-local,
-- changing selections for one executable does not affect another executable

local M = {}

local actions = require("systems.artifacts.actions")
local artifact = require("systems.artifacts.artifact")
local runner = require("systems.artifacts.runner")
local tools = require("systems.artifacts.tools")

function M.new(item, reader, opts, on_update)
	local s = {
		item = item,
		action = actions.list(item)[1],
		state = "idle",
		generation = 0,

		executables = {
			readelf = reader,
		},
		inputs = {},
	}

	opts = opts or {}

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

	function s.run(action, new_reader, input)
		if s.closed then
			return
		end

		-- reinspect the artifact incase it has been rebuilt
		local updated, err = artifact.identify(s.item.path)

		if not updated
			or updated.format ~= s.item.format
			or updated.machine ~= s.item.machine then
			vim.notify(
				err or "Artifact format or architecture changed. Reopen the inspector.",
				vim.log.levels.WARN
			)
			return
		end

		action = action or s.action

		local value

		if action and action.input then
			value, err = actions.normalize(
				action,
				input or s.inputs[action.id]
			)

			if err then
				vim.notify(err, vim.log.levels.WARN)
				return
			end
		end

		cancel()

		s.item = updated
		s.action = action

		s.result = nil
		s.error = nil
		s.reader = nil
		s.argv = nil

		s.value = value

		-- Non-ELF artifacts currently provide a raw byte preview
		if not s.action then
			s.state = "ready"
			on_update(s)
			return
		end

		s.inputs[action.id] = value

		local family = action.tool
		local executable = new_reader or s.executables[family]

		if not executable then
			executable, err = tools.resolve(
				s.item, family, opts
			)
		end

		if not executable then
			s.state = "error"
			s.error = err

			on_update(s)

			return
		end

		s.executables[family] = executable
		s.reader = executable

		s.argv, err = actions.argv(
			action, s.item, executable, value
		)

		if not s.argv then
			s.state = "error"
			s.error = err
			on_update(s)
			return
		end

		s.state = "running"
		on_update(s)

		local request = s.generation

		s.job, err = runner.run(
			s.argv,

			function(result)
			-- Ignore results from closed or superseded requests
			if s.closed or request ~= s.generation then
				return
			end

			s.job = nil
			s.result = result

			s.state =
				result.code == 0
				and result.signal == 0
				and "ready"
				or "error"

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

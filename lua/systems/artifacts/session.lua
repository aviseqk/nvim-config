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

	function s.is_current()
		return artifact.same(
			s.item,
			artifact.identify(s.item.path)
		)
	end

	function s.run(action, new_reader, input, context)
		if s.closed then
			return
		end

		-- reinspect the artifact incase it has been rebuilt
		local updated, err = artifact.identify(s.item.path)

		if not updated
			or updated.format ~= s.item.format
			or updated.machine ~= s.item.machine
			or updated.class ~= s.item.class
			or updated.endian ~= s.item.endian
			or updated.elf_type ~= s.item.elf_type then
			vim.notify(
				err or "Artifact format or architecture changed. Reopen the inspector.",
				vim.log.levels.WARN
			)
			return
		end

		context = context or (not action and s.context or nil)

		if context
			and not artifact.same(context.item, updated) then

			vim.notify("Artifact changed. Select a fresh symbol or address from a new report.",
			vim.log.levels.WARN)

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
		s.context = context

		s.result, s.error, s.reader, s.argv = nil, nil, nil, nil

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

		local request = s.generation

		local function fail(reason)
			s.state, s.error = "error", reason
			on_update(s)
		end

		local function launch(argv, done)
			s.job, err = runner.run(argv, function(result)
				if s.closed
					or request ~= s.generation then
					return
				end

				s.job = nil

				if not s.is_current() then
					fail("Artifact changed during inspection. Refresh or select a fresh action.")

					return
				end

				done(result)
			end)

			if not s.job then
				fail(err)
			end
		end

		local function execute(flavor)
			s.argv, err = actions.argv(
				action,
				s.item,
				executable,
				value,
				flavor
			)

			if not s.argv then
				fail(err)
				return
			end

			on_update(s)

			launch(s.argv, function(result)
				s.result = result

				s.state =
					result.code == 0
					and result.signal == 0
					and "ready" or "error"

				on_update(s)
			end)
		end

		s.state = "running"

		if action.id == "disasm_symbol" then
			on_update(s)

			-- as GNU and LLVM both use different arguments
			launch({
				executable,
				"--version",
			}, function(result)
				local flavor =
					result.code == 0
					and result.signal == 0
					and actions.objdump_flavor(result.stdout or "")

				if not flavor then
					fail("Could not identify GNU or LLVM objdump for symbol disassembly.")

					return
				end

				execute(flavor)
			end)

		else
			execute()
		end
	end

	return s

end

return M

-- State-management layer of the inspector
-- it stores the selected action,
-- executable associated with each family,
-- previously supplied action parameters,
-- constructed argument vector, the active subprocess and its result
-- history of traversed tools and reports within a single artifact session report

-- INFO: the selections in this state value are session-local,
-- changing selections for one executable does not affect another executable

local M = {}

local actions = require("systems.artifacts.actions")
local artifact = require("systems.artifacts.artifact")
local runner = require("systems.artifacts.runner")
local tools = require("systems.artifacts.tools")
local history = require("systems.artifacts.history")
local memory = require("systems.artifacts.memory")

-- Report state retained in each history entry
local snapshot_fields = {
	"item", "action", "state", "context", "result", "error", "reader", "argv", "value",
}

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
		history = history.new(16),
	}

	opts = opts or {}

	local memory_cache = {}
	local cancel_memory

	local function cancel()
		if cancel_memory then
			cancel_memory()
			cancel_memory = nil
		end

		s.generation = s.generation + 1

		if s.job and not s.job:is_closing() then
			s.job:close()
		end

		s.job = nil
	end

	function s.close()
		s.closed = true
		cancel()

		s.history.clear()
		memory_cache = {}
	end

	function s.is_current()
		return artifact.same(
			s.item,
			artifact.identify(s.item.path)
		)
	end

	-- record a completed report, incl an error report
	local function finish()
		local entry = {}

		for _, field in ipairs(snapshot_fields) do
			entry[field] = s[field]
		end

		s.history.record(
			entry,
			s.pending_history == "replace"
		)

		s.pending_history = nil
		on_update(s)
	end

	-- save the report window's cursor and scroll position
	function s.remember_view(view)
		local entry = s.history.current()

		if entry and not s.pending_history then
			entry.view = view
		end
	end

	-- restore a cached report without executing the prev tool
	function s.move_history(delta)
		if s.closed then
			return nil
		end

		if not s.is_current() then
			vim.notify(
				"Artifact changed. Run a fresh inspection before navigating history.",
				vim.log.levels.WARN
			)

			return nil
		end

		local entry

		if s.pending_history then
			-- going back while a command is running restores the last completed report
			if delta > 0 then
				vim.notify(
					"Inspection running. Go back to cancel it.",
					vim.log.levels.INFO
				)

				return nil
			end
			entry = s.history.current()
		else
			entry = s.history.step(delta)
		end

		if not entry then
			vim.notify("No report in that history direction", vim.log.levels.INFO)

			return nil
		end

		cancel()

		s.pending_history = nil

		for _, field in ipairs(snapshot_fields) do
			s[field] = entry[field]
		end

		on_update(s)
		return entry
	end

	function s.run(action, new_reader, input, context)
		if s.closed then
			return
		end

		local explicit_action = action ~= nil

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
			local raw_input = input

			if raw_input == nil then
				if explicit_action then
					raw_input = s.inputs[action.id]
				else
					raw_input = s.value
				end
			end

			value, err = actions.normalize(
				action,
				raw_input
			)

			if err then
				vim.notify(err, vim.log.levels.WARN)
				return
			end
		end

		-- new analysis pushes a new history entry, refresh and executable section replaces it.
		local mode = explicit_action and "push"
		    or s.pending_history or "replace"

		-- cached results belong to a particular artifact identity
		if not artifact.same(s.item, updated) then
			s.history.clear()
			memory_cache = {}
			mode = "push"
		end

		local previous_reader = not explicit_action and s.reader or nil

		cancel()

		s.pending_history = mode

		s.item = updated
		s.action = action
		s.context = context

		s.result, s.error, s.reader, s.argv = nil, nil, nil, nil

		s.value = value

		-- Non-ELF artifacts currently provide a raw byte preview
		if not s.action then
			s.state = "ready"
			finish()
			return true
		end

		s.inputs[action.id] = value

		local family = action.tool
		local executable = new_reader or previous_reader or s.executables[family]

		if not executable then
			executable, err = tools.resolve(
				s.item, family, opts
			)
		end

		if not executable then
			s.state = "error"
			s.error = err

			finish()
			return true
		end

		if new_reader or explicit_action
		    or not s.executables[family] then
			s.executables[family] = executable
		end

		s.reader = executable

		local request = s.generation

		local function fail(reason)
			s.state, s.error = "error", reason
			finish()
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

				finish()
			end)
		end

		s.state = "running"

		if action.structured then
			on_update(s)

			cancel_memory = memory.run(
				s.item,
				executable,
				action.id,
				value,
				memory_cache,

				function(output, reason)
					if s.closed
					    or request ~= s.generation then
						return
					end

					cancel_memory = nil

					if not output then
						fail(reason)
						return
					end

					s.result = {
						code = 0,
						signal = 0,

						stdout = table.concat(
							output.lines,
							"\n"
						),

						stderr = "",
						links = output.links,
					}

					s.state = "ready"

					finish()
				end
			)

		elseif action.id == "disasm_symbol" then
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

		return true
	end

	return s
end

return M

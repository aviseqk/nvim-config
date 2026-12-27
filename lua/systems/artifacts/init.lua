local M = {}
local api = vim.api

local function warn(message)
	vim.notify(message, vim.log.levels.WARN, { title = "Artifact Inspector" })
end

local function inspect(path, prompt, opts)
	local item, err = require("systems.artifacts.artifact").identify(path)
	if not item then
		warn(err or "Could not inspect file")
		return
	end

	local ui = require("systems.artifacts.ui")

	if item.format ~= "elf" then
		ui.open(item, nil, opts)
		return
	end

	require("systems.artifacts.tools").choose(
		item,
		"readelf",
		opts,
		prompt,
		function(reader, reason)
			if not reader then
				warn(reason)
				return
			end

			ui.open(item, reader, opts)
		end,
		require("systems.artifacts.ui.picker").select
	)
end

function M.setup(opts)
	opts = opts or {}

	api.nvim_create_user_command("ArtifactInspect", function(command)
		if command.args ~= "" then
			inspect(command.args, command.bang, opts)
			return
		end

		vim.ui.input({ prompt = "Artifact path: ", completion = "file" }, function(path)
			if path and path ~= "" then
				inspect(path, command.bang, opts)
			end
		end)

	end, {
		nargs = "?",
		complete = "file",
		bang = true,
		desc = "Inspect an artifact(! to choose ELF reader)",
	})
end

return M

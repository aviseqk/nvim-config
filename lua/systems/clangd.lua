-- This module manages the clangd integration, at systems-level, currently featured for linux

local M = {}

local api = vim.api
local lsp = vim.lsp

-- One managed session per workspace and project.
local sessions = {}

local function key(workspace, project)
	return workspace.root .. "\0" .. project.id
end

-- Reconcile the project's managed client with its currently resolved build profile.
local function sync(id, ctx, force)
	local s = sessions[id]

	local p = ctx.active_profile

	local reason = ctx.workspace_error
	    or ctx.inventory_error
	    or ctx.profile_error

	if not reason and not p then
		reason = "Select a build profile"
	elseif not reason then
		local db = vim.fs.joinpath(p.build_dir, "compile_commands.json")

		local stat = vim.uv.fs_stat(db)

		if not stat
		    or stat.type ~= "file"
		    or stat.size == 0
		    or vim.fn.filereadable(db) ~= 1
		then
			reason =
			    "Database missing, empty or unreadable: "
			    .. db
		end
	end

	local client = s.client and lsp.get_client_by_id(s.client)

	if client and not client:is_stopped() then
		-- Reuse the client when the selected compilation environment is unchanged.
		if not force
		    and not reason
		    and s.profile == p.id
		    and s.dir == p.build_dir
		then
			for b in pairs(s.buffers) do
				if not lsp.buf_is_attached(
					    b,
					    client.id
				    ) then
					lsp.buf_attach_client(b, client.id)
				end
			end

			return
		end

		-- Detach only buffers belonging to our previously managed client.
		for _, b in ipairs(
			vim.tbl_keys(client.attached_buffers)
		) do
			lsp.buf_detach_client(b, client.id)
		end

		client:stop()
	end

	s.client = nil

	-- Never silently substitute a different build.
	if reason then
		if force or s.reason ~= reason then
			vim.notify("clangd paused: " .. reason, vim.log.levels.WARN)
		end

		s.reason = reason

		return
	end

	s.reason = nil

	-- Preserve the existing clangd configuration, capabilities and user preferences.
	local cfg = vim.deepcopy(lsp.config.clangd)

	cfg.name = "clangd"
	cfg.root_dir = p.project_root

	cfg.cmd[#cfg.cmd + 1] = "--compile-commands-dir=" .. p.build_dir

	local first = next(s.buffers)

	if not first then
		return
	end

	s.profile = p.id
	s.dir = p.build_dir

	-- Session reuse is handled explicitly above.
	-- Prevent accidental reuse based only on source root.
	s.client = lsp.start(cfg, {
		bufnr = first,

		reuse_client = function()
			return false
		end,
	})

	if s.client then
		for b in pairs(s.buffers) do
			if b ~= first then
				lsp.buf_attach_client(b, s.client)
			end
		end
	end
end

function M.setup()
	if M.installed then
		return
	end

	M.installed = true

	-- Preserve the original root resolution behaviour for ordinary projects.
	local upstream = lsp.config.clangd.root_dir

	local group = api.nvim_create_augroup(
		"SystemsClangd",
		{ clear = true }
	)

	-- Determine whether a loaded buffer is eligible
	-- for clangd using the configured filetypes.
	local function eligible(b)
		return api.nvim_buf_is_loaded(b)
		    and vim.bo[b].buftype == ""
		    and vim.tbl_contains(
			    lsp.config.clangd.filetypes,
			    vim.bo[b].filetype
		    )
	end

	-- Remove a buffer from its managed session.
	-- Retire the session when its final buffer leaves.
	local function forget(b)
		for id, s in pairs(sessions) do
			if s.buffers[b] then
				s.buffers[b] = nil

				if s.client
				    and lsp.buf_is_attached(b, s.client)
				then
					lsp.buf_detach_client(b, s.client)
				end

				if not next(s.buffers) then
					vim.schedule(function()
						-- A rename or another activation may
						-- already have restored this session.
						if sessions[id] ~= s
						    or next(s.buffers)
						then
							return
						end

						sessions[id] = nil

						local client = s.client
						    and lsp.get_client_by_id(s.client)

						if client and not client:is_stopped() then
							client:stop()
						end
					end)
				end
			end
		end
	end

	-- Remember managed buffers undergoing a rename.
	local moving = {}

	api.nvim_create_autocmd({
		"BufUnload",
		"BufFilePre",
		"FileType",
	}, {
		group = group,

		callback = function(ev)
			if ev.event == "BufFilePre" then
				for _, s in pairs(sessions) do
					if s.buffers[ev.buf] then
						moving[ev.buf] = true
					end
				end
			elseif ev.event == "BufUnload" then
				moving[ev.buf] = nil
			end

			-- Repeated compatible FileType events should
			-- preserve the existing session.
			if ev.event ~= "FileType"
			    or not eligible(ev.buf)
			then
				forget(ev.buf)
			end
		end,
	})

	-- Intercept clangd activation for managed projects.
	lsp.config("clangd", {
		root_dir = function(b, on_dir)
			local ctx = require(
				"systems.context"
			).resolve(b)

			if ctx and (
				    ctx.workspace_error
				    or ctx.inventory_error
				    or ctx.profile_error
			    ) then
				vim.notify(
					ctx.workspace_error
					or ctx.inventory_error
					or ctx.profile_error,

					vim.log.levels.WARN
				)

				return
			end

			-- Preserve ordinary clangd operation for
			-- projects outside our managed Linux builds.
			if not ctx
			    or not ctx.workspace
			    or not ctx.project
			    or ctx.project.kind ~= "linux"
			    or ctx.profile_selection == "none"
			then
				if type(upstream) == "function" then
					return upstream(b, on_dir)
				end

				return on_dir(upstream)
			end

			local id = key(
				ctx.workspace,
				ctx.project
			)

			sessions[id] = sessions[id] or {
				buffers = {},
			}

			sessions[id].buffers[b] = true

			sync(id, ctx)
		end,
	})

	-- Re-evaluate ownership after the buffer receives a new filename.
	api.nvim_create_autocmd("BufFilePost", {
		group = group,

		callback = function(ev)
			local b = ev.buf

			local managed = moving[b]

			moving[b] = nil

			if not lsp.is_enabled("clangd")
			    or not eligible(b)
			then
				return
			end

			-- Leave unrelated ordinary projects alone
			-- unless a rename enters a managed project.
			if not managed then
				local ctx = require(
					"systems.context"
				).resolve(b)

				if not ctx
				    or not ctx.workspace
				    or not ctx.project
				    or ctx.project.kind ~= "linux"
				    or ctx.profile_selection == "none"
				then
					return
				end
			end

			local cfg = vim.deepcopy(lsp.config.clangd)

			local path = api.nvim_buf_get_name(b)

			-- A previously ordinary buffer may now belong
			-- to a managed kernel project.
			for _, client in ipairs(lsp.get_clients({
				bufnr = b,
				name = "clangd",
			})) do
				lsp.buf_detach_client(b, client.id)
			end

			-- Reuse the existing activation policy.
			cfg.root_dir(b, function(root)
				if not eligible(b)
				    or api.nvim_buf_get_name(b) ~= path
				then
					return
				end

				cfg.root_dir = root
				    or (
					    cfg.root_markers
					    and vim.fs.root(b, cfg.root_markers)
				    )

				lsp.start(cfg, {
					bufnr = b,
					reuse_client = cfg.reuse_client,
				})
			end)
		end,
	})

	-- Explicitly restart or retry the current project's managed clangd session.
	api.nvim_create_user_command(
		"SystemsClangdRestart",
		function()
			local b = api.nvim_get_current_buf()

			for id, s in pairs(sessions) do
				if s.buffers[b] then
					local ctx, err = require(
						"systems.context"
					).resolve(b)

					return sync(id, ctx or {
						profile_error =
						    err or "Cannot resolve profile",
					}, true)
				end
			end

			vim.notify(
				"Open a managed Linux C buffer first",
				vim.log.levels.WARN
			)
		end,
		{
			desc = "Restart clangd for this managed project",
		}
	)

	-- Respond to explicit profile selection and resets.
	api.nvim_create_autocmd("User", {
		group = group,
		pattern = "SystemsProfileChanged",

		callback = function(ev)
			local id = key(
				ev.data.workspace,
				ev.data.project
			)

			local s = sessions[id]

			if not s then
				return
			end

			local b = next(s.buffers)

			if b then
				local ctx, err = require(
					"systems.context"
				).resolve(b)

				sync(id, ctx or {
					profile_error =
					    err or "Cannot resolve profile",
				})
			end
		end,
	})
end

return M

local M = {}

-- Collect Linux-specific context for a source buffer
function M.collect(buf)
	local ctx, err = require("systems.context").resolve(buf)

	if not ctx then
		return nil, err
	end

	local failure = ctx.workspace_error
		or ctx.inventory_error or ctx.profile_error

	if failure then
		return nil, failure
	end

	if not ctx.project or ctx.project.kind ~= "linux" then
		return nil, "Current file is outside a Linux source tree"
	end

	local root = ctx.project.root

	local rel = vim.fs.relpath(root, ctx.file)

	if not rel then
		return nil, "Cannot resolve source-relative path"
	end

	local p = ctx.active_profile

	local result = {
		root = root,
		source = rel,
		rows = {},
		selection = ctx.profile_selection or "no active profile",
	}

	local section = "SOURCE CANDIDATES"

	-- record candidate files and their current availability
	local function add(dir, name, binary)
		local path = vim.fs.joinpath(dir, name)

		local st, _, code = vim.uv.fs_stat(path)

		local state = st and st.type
			or (code == "ENOENT" and "missing" or "unavailable")

		table.insert(result.rows, {
			section = section,
			name = name,
			path = path,
			state = state,
			binary = binary,
		})
	end

	-- Files associated with the source directory
	local parent = vim.fs.dirname(ctx.file)

	add(parent, "Kbuild")
	add(parent, "Makefile")
	add(parent, "Kconfig")

	add(root, "compile_commands.json")

	-- source inspection remains available without an active build
	if not p then
		return result
	end

	local dir = p.build_dir

	section = "BUILD CANDIDATES"

	result.profile = p.id
	result.build = dir

	result.identity = require("systems.linux.metadata").identity(dir)

	-- config, generated headers and build metadata
	for _, name in ipairs({
		".config",
		"include/config/auto.conf",
		"include/config/kernel.release",
		"include/generated/compile.h",
		"include/generated/utsrelease.h",
		"include/generated/autoconf.h",
		"include/generated/asm-offsets.h",
		"include/generated/bounds.h",
		"System.map",
		"Module.symvers",
		"modules.order",
		"modules.builtin",
		"compile_commands.json",
	}) do
		add(dir, name)
	end

	add(dir, "vmlinux", true)

	-- Conventional Kbuild output candidates for C and assembly
	local stem = rel:match("^(.*)%.[cSs]$")

	if stem then
		local prefix, base = stem:match("^(.-)([^/]+)$")

		add(dir, stem .. ".o", true)

		add(dir, prefix .. "." .. base .. ".o.cmd")

		add(dir, prefix .. "built-in.a", true)
	end

	return result
end

return M

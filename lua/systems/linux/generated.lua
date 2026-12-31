-- Discover generated Linux kernel headers and metadata
local M = {}

local uv = vim.uv
local join = vim.fs.joinpath

-- Categorize a build-relative generated file
local function category(name)
	if name:match("^include/config/")
		or name == "include/generated/autoconf.h"
	then
		return "CONFIGURATION"
	end

	if name == "include/generated/compile.h"
		or name == "include/generated/utsrelease.h"
	then
		return "BUILD IDENTITY"
	end

	local arch = name:match("^arch/([^/]+)/")

	local uapi = name:find("generated/uapi/", 1, true)

	if arch then
		return arch .. (uapi and " / UAPI" or " / GENERATED")
	end

	return uapi and "UAPI" or "GENERATED HEADERS"
end

-- Discover files belonging to a selected build
function M.list(d)
	local rows = {}
	local seen = {}

	if not d.build then
		return rows
	end

	local function add(row)
		if seen[row.name] then
			return
		end

		seen[row.name] = true

		local copy = vim.tbl_extend("force", row, {
			group = category(row.name),
		})

		rows[#rows + 1] = copy
	end

	-- retain the known metadata entries from LinuxContext
	for _, row in ipairs(d.rows) do
		if row.section == "BUILD CANDIDATES"
			and row.name:match("^include/")
		then
			add(row)
		end
	end

	-- bound synchronous traversal
	local remaining = 4096
	local warning

	local function scan(rel, depth)
		if remaining <= 0 or depth > 12 then
			warning = "Scan limit reached. Results are partial"
			return
		end

		local path = join(d.build, rel)

		if depth == 0 and rel ~= "arch" then
			local parent = uv.fs_lstat(vim.fs.dirname(path))

			if parent and parent.type == "link" then
				return
			end
		end

		local stat, _, code = uv.fs_lstat(path)

		if not stat then
			if code ~= "ENOENT" then
				warning = "Cannot inspect " .. rel
			end

			return
		end

		if stat.type ~= "directory" then
			return
		end

		local dir = uv.fs_scandir(path)

		if not dir then
			warning = "Cannot read " .. rel
			return
		end

		while true do
			local name, kind = uv.fs_scandir_next(dir)

			if not name then
				break
			end

			if remaining <= 0 then
				warning = "Scan limit reached. Results are partial"
				break
			end

			remaining = remaining - 1

			local child = rel .. "/" .. name

			if kind == "directory" then
				if rel == "arch" then
					-- only inspect generated architecture headers
					scan(child .. "/include/generated", 0)
				else
					scan(child, depth + 1)
				end

			elseif rel ~= "arch"
				and kind == "file"
				and name:match("%.h$")
				and not child:find("[\r\n]")
			then
				add({
					name = child,
					path = join(d.build, child),
					state = "file",
				})
			end
		end
	end

	-- generic generated headers
	scan("include/generated", 0)

	-- arch-specific generated headers
	scan("arch", 0)

	table.sort(rows, function(a, b)
		if a.group == b.group then
			return a.name < b.name
		end

		return a.group < b.group
	end)

	return rows, warning
end

return M

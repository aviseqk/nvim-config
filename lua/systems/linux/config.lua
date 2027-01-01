-- Kernel Configuration awareness module

local M = {}

-- resolve a configuration from an existing linux context
function M.read(d)
	if not d.build then
		return nil, "Select a Linux build profile first."
	end

	return M.read_path(
		vim.fs.joinpath(d.build, ".config")
	)
end

-- read an arbitrary kernel configuration file
function M.read_path(path)
	local st = vim.uv.fs_stat(path)

	if not st or st.type ~= "file" then
		return nil, "Unavailable: " .. path
	end

	if st.size > 4194304 then
		return nil, ".config exceeds 4MiB"
	end

	local ok, lines = pcall(vim.fn.readfile, path, "", 50001)

	if not ok then
		return nil, "Cannot read " .. path
	end

	if #lines > 50000 then
		return nil, ".config exceeds 50000 lines"
	end

	local c = {
		path = path,
		lines = lines,
		rows = {},
		by_name = {},

		counts = {
			y = 0, m = 0, n = 0, value = 0,
		},
	}

	for i, line in ipairs(lines) do
		local name, value = line:match("^(CONFIG_[%w_]+)=(.*)$")

		if not name then
			name = line:match(
				"^# (CONFIG_[%w_]+) is not set%s*$"
			)

			value = "n"
		end

		if name then
			if c.by_name[name] then
				return nil, "Duplicate symbol: " .. name
			end

			local kind =
				(value == "y" or value == "m" or value == "n")
				and value or "value"

			local row = {
				name = name,
				value = value,
				lnum = i,
				path = path,
				state = "file",
			}

			c.counts[kind] = c.counts[kind] + 1

			c.rows[#c.rows + 1] = row
			c.by_name[name] = row

		end
	end

	if #c.rows == 0 then
		return nil, "No configuration symbols in " .. path
	end

	return c
end

return M

local M = {}

-- Header readers only. A working readelf does not yet prove objdump target support
local defaults = {
	"readelf", "llvm-readelf",
	"aarch64-none-linux-gnu-readelf", "aarch64-linux-gnu-readelf",
	"aarch64-none-elf-readelf", "arm-none-eabi-readelf",
	"riscv64-unknown-elf-readelf",
}

function M.readers(opts)
	local found, seen = {}, {}
	local function add(name)
		-- preserve the invocation name, e.g. llvm-readelf symlinked to llvm-readobj.
		local path = vim.fn.exepath(name)
		if path ~= "" and not seen[path] then
			seen[path] = true
			found[#found + 1] = path
		end
	end

	if opts.readelf then
		add(opts.readelf)
	end

	for _, name in ipairs(opts.readers or {}) do
		add(name)
	end
	for _, name in ipairs(defaults) do
		add(name)
	end
	return found
end


function M.choose(opts, prompt, callback, select)
	if not prompt and opts.readelf then
		local path = vim.fn.exepath(opts.readelf)
		if path == "" then
			return callback(nil, "Configured reader unavailable: " .. opts.readelf)
		end
		return callback(path)
	end

	local readers = M.readers(opts)

	if #readers == 0 then
		return callback(nil, "Cannot find readelf or llvm-readelf. Configure an executable path.")
	end

	if prompt then
		local picker = select or vim.ui.select

		picker(
			readers,
			{ prompt = "ELF reader (Enter / Esc)" },
			function(choice)
				if choice then
					callback(choice)
				end
			end
		)
	else
		callback(readers[1])
	end
end

return M

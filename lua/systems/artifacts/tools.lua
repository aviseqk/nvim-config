-- This module is responsible for all variety of toolchain-resolution related to artifact inspection

local M = {}

local families = {
	readelf = true,
	objdump = true,
	nm = true,
	addr2line = true,
	size = true,
	strings = true,
}

local cross_prefixes = {
	AArch64 = {
		"aarch64-none-linux-gnu-",
		"aarch64-linux-gnu-",
		"aarch64-none-elf-",
		"aarch64-elf-",
	},

	ARM = {
		"arm-linux-gnueabihf-",
		"arm-linux-gnueabi-",
		"arm-none-eabi-",
	},

	["RISC-V"] = {
		"riscv64-linux-gnu-",
		"riscv64-unknown-elf-",
		"riscv32-unknown-elf-",
	},

	["x86-64"] = {
		"x86_64-linux-gnu-",
		"x86_64-elf-",
	},

	i386 = {
		"i686-linux-gnu-",
		"i686-elf-",
	},
}

local function configured(opts, family)
	return (opts.tools or {})[family]
	or (family == "readelf" and opts.readelf or nil)
end

local function native_target(machine)
	local host = vim.uv.os_uname().machine

	return (host == "x86_64" and (machine == "x86_64" or machine == "i386" ))
	or (host == "aarch64" and machine == "AArch64")
	or (host:match("^arm") and machine == "ARM")
	or (host:match("^riscv") and machine == "RISC-V")
end

-- return ordered choices and the preferred automatic executable
function M.candidates(item, family, opts)
	assert(
		families[family],
		"Unknown tool family: " .. tostring(family)
	)

	opts = opts or {}

	local machine = item and item.machine

	local generic = family == "readelf" or family == "strings"

	local native_ok = generic or native_target(machine)

	local seen = {}
	local found = {}
	local preferred

	local function add(name, automatic)
		if not name then
			return
		end

		local path = vim.fn.exepath(name)

		if path == "" then
			return
		end

		-- preserve invocation paths. as LLVM executables can be symlinks
		-- whose names determine their behaviour
		if not seen[path] then
			found[#found + 1] = path
			seen[path] = true
		end

		if automatic and not preferred then
			preferred = path
		end
	end

	local function cross(target)
		for _, prefix in ipairs(
			(opts.prefixes or {})[target] or {}
		) do
			add(prefix .. family, true)
		end

		for _, prefix in ipairs(
			cross_prefixes[target] or {}
		) do
			add(prefix .. family, true)
		end
	end

	add(configured(opts, family), true)

	-- compatibility with our existing readelf config
	if family == "readelf" then
		for _, reader in ipairs(opts.readers or {}) do
			add(reader, true)
		end
	end

	if native_ok then
		add(family, true)
		add("llvm-" .. family, true)

		if machine then
			cross(machine)
		end
	else
		if machine then
			cross(machine)
		end

		add("llvm-" .. family, true)

		-- manual fallback only for foreign targets
		add(family, false)
	end

	if not machine then
		local targets = vim.tbl_keys(cross_prefixes)

		table.sort(targets)

		for _, target in ipairs(targets) do
			cross(target)
		end
	end

	return found, preferred
end

-- the original readelf discovery API
function M.readers(opts)
	local found = M.candidates(nil, "readelf", opts)

	return found
end

function M.resolve(item, family, opts)
	opts = opts or {}

	local explicit = configured(opts, family)

	if explicit then
		local path = vim.fn.exepath(explicit)

		if path == "" then
			return nil,
			"Configured " .. family .. " unavailable: " .. explicit
		end

		return path
	end

	local choices, preferred = M.candidates(item, family, opts)

	if preferred then
		return preferred
	end

	if #choices > 0 then
		return nil,
			"No matching cross-tool or LLVM " .. family
			.. " found. Press t to try an installed executable manually."
	end

	return nil, "No executable found for " .. family .. ". Install or configure one."
end

function M.choose(item, family, opts, prompt, callback, select)
	if not prompt then
		return callback(M.resolve(item, family, opts))
	end

	local choices = M.candidates(item, family, opts)

	if #choices == 0 then
		return callback(nil, "No executable found for " .. family)
	end

	local picker = select or vim.ui.select

	picker(
		choices,
		{ prompt = family .. " executable (Enter / Esc)", },
		function(choice)
			if choice then
				callback(choice)
			end
		end
	)

end

return M

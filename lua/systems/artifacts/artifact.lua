local M = {}
local uv = vim.uv

local machines = {
	[3] = "i386", [8] = "MIPS", [20] = "PowerPC", [21] = "PowerPC64",
	[40] = "ARM", [62] = "x86-64", [183] = "AArch64", [243] = "RISC-V",
	[247] = "BPF", [258] = "LoongArch",
}

-- Read atmost one ELF64 header, even for a multi-GiB vmlinux.
-- Only decode identification fields, leave addresses and full headers to readelf
function M.identify(path)
	if type(path) ~= "string" or path == "" or path:find("[%z\r\n]") then
		return nil, "Expected a single file path"
	end
	if path:sub(1, 2) == "~/" then
		path = vim.fn.expand("~") .. path:sub(2)
	elseif path:sub(1, 1) ~= "/" then
		path = vim.fn.getcwd() .. "/" .. path
	end

	local absolute, err = uv.fs_realpath(path)
	if not absolute then
		return nil, err
	end
	if absolute:find("[\r\n]") then
		return nil, "Unsupported newline in file path"
	end

	local stat, stat_err = uv.fs_stat(absolute)
	if not stat or stat.type ~= "file" then
		return nil, stat_err or ("Expected a regular file: " .. absolute)
	end

	local fd, open_err = uv.fs_open(absolute, "r", 0)
	if not fd then
		return nil, open_err
	end

	local opened, fstat_err = uv.fs_fstat(fd)

	if not opened or opened.type ~= "file" then
		uv.fs_close(fd)

		return nil, fstat_err or "Expected a regular file"
	end

	stat = opened

	local bytes, read_err = uv.fs_read(fd, 64, 0)
	uv.fs_close(fd)
	if not bytes then
		return nil, read_err
	end
	if #bytes == 0 then
		return nil, "Empty artifact: " .. absolute
	end

	local item = {
		path = absolute,
		size = stat.size,
		bytes = bytes,
		format = "unknown",

		identity = {
			dev = stat.dev,
			ino = stat.ino,
			size = stat.size,
			mtime = stat.mtime,
			ctime = stat.ctime,
		},
	}

	if bytes:sub(1, 4) ~= "\127ELF" then
		if bytes:sub(1, 8) == "!<arch>\n" or bytes:sub(1, 8) == "!<thin>\n" then
			item.format = "archive"
		end
		return item
	end

	local class, data = bytes:byte(5, 6)
	if #bytes < 16 then
		return nil, "Truncated ELF indentification"
	end
	if (class ~= 1 and class ~= 2) or (data ~= 1 and data ~= 2) or bytes:byte(7) ~= 1 then
		return nil, "Invalid ELF class, byte order or identification version"
	end
	if #bytes < (class == 1 and 52 or 64) then
		return nil, "Truncated ELF header"
	end

	-- e_machine is a 16-bit value at byte offset 18 in both ELF classes, so
	local a, b = bytes:byte(19, 20)
	local machine = data == 1 and (a + 256 * b) or (256 * a + b)
	local t1, t2 = bytes:byte(17, 18)

	item.elf_type =
		data == 1 and (t1 + 256 * t2)
		or (256 * t1 + t2)

	item.format = "elf"
	item.class = class == 1 and "ELF32" or "ELF64"
	item.endian = data == 1 and "little" or "big"
	item.machine = machines[machine] or ("EM_" .. machine)

	return item
end

function M.same(a, b)
	return a ~= nil
		and b ~= nil
		and a.path == b.path
		and vim.deep_equal(a.identity, b.identity)
end

return M

-- This module is responsible for analysis and context-extraction, it interprets known inspection
-- output and constructs information that can be passed to another inspection action (maybe, a diff tool)

local M = {}

-- addresses are strings, never Lua numbers
function M.address(value)
	if type(value) ~= "string" then
		return nil
	end

	local hex = value:gsub("^0[xX]", "")

	if #hex == 0 or #hex > 16
		or not hex:match("^%x+$") then
		return nil
	end

	return "0x" .. hex:lower()
end

local function digits(value)
	local hex = M.address(value)

	if not hex then
		return nil
	end

	return string.rep("0", 18 - #hex) .. hex:sub(3)
end

-- validate two hexadecimal addresses
function M.range(value)
	if type(value) ~= "string" then
		return nil, "Expected START STOP"
	end

	local start, stop = value:match("^(%S+)%s+(%S+)$")

	start, stop = M.address(start), M.address(stop)

	if not start or not stop
		or digits(start) >= digits(stop) then

		return nil, "Enter START STOP in hex, with START < STOP"
	end

	return start .. " " .. stop
end

-- exact unsigned 64-bit addition, one hexadecimal digit at a time
function M.add(a, b)
	a, b = digits(a), digits(b)

	if not a or not b then
		return nil
	end

	local out, carry = {}, 0

	for i = 16, 1, -1 do
		local n = tonumber(a:sub(i, i), 16) + tonumber(b:sub(i, i), 16) + carry

		out[i] = ("%x"):format(n % 16)
		carry = math.floor(n / 16)
	end

	if carry ~= 0 then
		return nil
	end

	return "0x" .. table.concat(out)
end

-- compare two unsigned 64-bit hexadecimal values
function M.compare(a, b)
	a, b = digits(a), digits(b)

	if not a or not b then
		return nil
	end

	return a == b and 0 or (a < b and -1 or 1)
end

-- exact unsigned 64-bit subtraction
function M.subtract(a, b)
	a, b = digits(a), digits(b)

	if not a or not b or a < b then
		return nil
	end

	local out, borrow = {}, 0

	for i = 16, 1, -1 do
		local n = tonumber(a:sub(i, i), 16) - tonumber(b:sub(i, i), 16) - borrow

		borrow = n < 0 and 1 or 0

		out[i] = ("%x"):format(n % 16)
	end

	return "0x" .. table.concat(out)
end

-- readelf prints sizes in decimal or sometimes explicitly in hexadecimal
function M.size_hex(value)
	if type(value) ~= "string" then
		return nil
	end

	if value:match("^0[xX]") then
		return M.address(value)
	end

	if not value:match("^%d+$")
		or #value > 20 then
		return nil
	end

	local hex = "0x0"

	for digit in value:gmatch(".") do
		local twice = M.add(hex, hex)
		local four = M.add(twice, twice)
		local eight = M.add(four, four)

		hex = M.add(
			M.add(eight, twice),
			("%x"):format(tonumber(digit))
		)

		if not hex then
			return nil
		end
	end
	return hex
end

function M.symbol(value)
	if type(value) ~= "string"
		or value == ""
		or value:find("[%s,%z]") then

		return nil
	end

	return value
end

--parse only stdout rows belonging to known actions
function M.selection(action, line)
	local id = action.id

	local address, size, name, code

	if id == "nm_all"
		or id == "nm_defined"
		or id == "nm_sizes" then

		local kind

		if id == "nm_sizes" then
			address, size, kind, name = line:match(
				"^%s*(%x+)%s+(%x+)%s+(%a)%s+(%S+)%s*$"
			)
		else
			address, kind, name = line:match(
				"^%s*(%x+)%s+(%a)%s+(%S+)%s*$"
			)
		end

		-- exclude undefined, absolute, debug and unallocated/common symbols
		if not kind or not kind:match("^[TtWwDdBbRrVvSsGg]$") then
			return nil
		end

		code = kind == "T" or kind == "t"
		size = M.address(size)

	elseif id == "symbols"
		or id == "dynamic_symbols" then

		local kind, ndx

		address, size, kind, ndx, name = line:match(
			"^%s*%d+:%s+(%x+)%s+(%S+)%s+(%S+)%s+%S+%s+%S+%s+(%S+)%s+(%S+)"
		)

		if not ndx or not ndx:match("^%d+$") then
			return nil
		end

		if kind == "TLS"
			or kind == "SECTION"
			or kind == "FILE" then
			return nil
		end

		code = kind == "FUNC" or kind == "IFUNC"
		size = M.size_hex(size)

	elseif action.tool == "objdump" then

		address, name = line:match(
			"^%s*(%x+)%s+<(.*)>:%s*$"
		)

		if not address then
			address = line:match(
				"^%s*(%x+):%s+%x+%s"
			)
		end

		-- labels maybe synthetic, e.g. symbol+offset
		-- do not send them back as raw symbol names
		code = true
		name = nil
	end

	address = M.address(address)

	if not address then
		return nil
	end

	return {
		address = address,
		size = size,
		symbol = name,
		code = code,
		from = id,
	}
end

-- build the operations relavantly applicable to the selection
function M.choices(ctx)
	local choices = {}

	if ctx.code then
		local stop = ctx.size and M.add(ctx.address, ctx.size)

		local range = stop and M.range(ctx.address .. " " .. stop)

		if range then
			choices[#choices + 1] = {
				label = "Disassemble symbol range: " .. range,
				id = "disasm_range",
				input = range,
			}
		end

		if M.symbol(ctx.symbol)
			and not ctx.symbol:find("@", 1, true) then

			choices[#choices + 1] = {
				label = "Disassemble by name: " .. ctx.symbol,
				id = "disasm_symbol",
				input = ctx.symbol,
			}
		end

		-- when no valid size is available, offer an explicitly
		-- bounded 64-byte inspection window
		if not range then
			stop = M.add(ctx.address, "0x40")

			range = stop and M.range(ctx.address .. " " .. stop)

			if range then
				choices[#choices + 1] = {
					label = "Disassemble 64-byte window: " .. range,
					id = "disasm_range",
					input = range,
				}
			end
		end
	end

	choices[#choices + 1] = {
		label = "Address to source: " .. ctx.address,
		id = "addr2line",
		input = ctx.address,
	}

	choices[#choices + 1] = {
		label = "Inspect linked address: " .. ctx.address,
		id = "mem_address",
		input = ctx.address,
	}

	return choices
end

-- the accessible absolute source paths are opened
function M.source(line)
	line = line:gsub(
		"%s+%(discriminator %d+%)$",
		""
	)

	local path, row =
		line:match("^(.*):(%d+):%d+$")

	if not path then
		path, row = line:match("^(.*):(%d+)$")
	end

	row = tonumber(row)

	if not path or path:sub(1, 1) ~= "/" or not row
		or row < 1 or row > 2147483647 then
		return nil
	end

	local stat = vim.uv.fs_stat(path)

	if stat and stat.type == "file" then
		return path, row
	end
end

return M

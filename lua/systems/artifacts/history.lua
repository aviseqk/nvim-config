-- This module is there to purely manage the inspector's history entries
-- for the functional jumps we make between different reports but of connected entities
-- It is deliberately and entirely independent of artifact inspector's UI state and external tools

local M = {}

-- one bounded history per inspector session
function M.new(limit)
	local h = {
		entries = {},
		index = 0,
		limit = limit or 16,
	}

	function h.clear()
		h.entries = {}
		h.index = 0
	end

	function h.current()
		return h.entries[h.index]
	end

	function h.record(entry, replace)
		if replace and h.index > 0 then
			h.entries[h.index] = entry
			return
		end

		-- a new visit after Back discards the prev forward branch
		for i = #h.entries, h.index + 1, -1 do
			h.entries[i] = nil
		end

		h.entries[#h.entries + 1] = entry

		-- keep history bounded
		if #h.entries > h.limit then
			table.remove(h.entries, 1)
		end

		h.index = #h.entries
	end

	function h.step(delta)
		local next_index = h.index + delta
		local entry = h.entries[next_index]

		if not entry then
			return nil
		end

		h.index = next_index

		return entry
	end

	return h
end

return M

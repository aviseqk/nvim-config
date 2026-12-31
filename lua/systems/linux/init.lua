-- Linux kernel development subsystem

local M = {}

function M.open()
	require("systems.linux.ui").open()
end

return M

-- Shared neovim utitilies for systems inspection interfaces
local M = {}

local api = vim.api

-- Create an unlisted, read-only inspection buffer.
function M.buffer(filetype)
	local buf = api.nvim_create_buf(false, true)

	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].modeline = false
	vim.bo[buf].filetype = filetype
	vim.bo[buf].modifiable = false

	vim.b[buf].miniindentscope_disable = true

	return buf
end

-- Replace the contents of an inspection buffer.
function M.write(buf, lines)
	if not api.nvim_buf_is_valid(buf) then
		return
	end

	vim.bo[buf].modifiable = true

	api.nvim_buf_set_lines(buf, 0, -1, false, lines)

	vim.bo[buf].modified = false
	vim.bo[buf].modifiable = false
end

-- Apply common inspection window options.
function M.configure(win, title)
	local wo = vim.wo[win][0]

	wo.number = false
	wo.relativenumber = false
	wo.signcolumn = "no"
	wo.foldcolumn = "0"
	wo.foldmethod = "manual"
	wo.list = false
	wo.spell = false
	wo.wrap = false
	wo.colorcolumn = ""
	wo.winbar = title or ""
	wo.conceallevel = 0
end

return M

local function map(mode, lhs, rhs, opts)
    opts = vim.tbl_extend("force", {
        noremap = true,
        silent = true,
    }, opts or {})

    vim.keymap.set(mode, lhs, rhs, opts)
end

-- center search results
map("n", "n", "nzz", {
    desc = "Next search result, centered",
})

map("n", "N", "Nzz", {
    desc = "Previous search result, centered",
})

-- Navigate wrapped lines by screen line
map("n", "k", function()
    return vim.v.count == 0 and "gk" or "k"
end, {
    expr = true,
    desc = "Move up by screen line",
})

map("n", "j", function()
    return vim.v.count == 0 and "gj" or "j"
end, {
    expr = true,
    desc = "Move down by screen line",
})


-- better visual indentation
map("v", "<", "<gv", {
    desc = "Indent left and retain selection"
})

map("v", ">", ">gv", {
    desc = "Indent right and retain selection"
})


-- paste over currently selected text without yanking it or overwriting the unnamed register
map("v", "p", '"_dP', {
    desc = "Paste without overwriting register",
})

-- Cancel search highlighting with ESC
map("n", "<ESC>", "<cmd>nohlsearch<CR>", {
    desc = "Clear search highlighting",
})

-- Switch tab
map("n", "<C-Left>", "<cmd>tabprevious<CR>", {
    desc = "Previous tab",
})
map("n", "<C-Right>", ":tabnext<CR>", {
    desc = "Next tab",
})

-- Move selected line / block of text in visual mode
map("x", "K", ":move '<-2<CR>gv-gv", {
    desc = "Move selected lines up",
})
map("x", "J", ":move '>+1<CR>gv-gv", {
    desc = "Move selected lines down",
})

-- starlite mappings
map("n", "*", function()
    require("starlite").star()
end, {
    desc = "Starlite: search word",
})

map("n", "g*", function()
    require("starlite").g_star()
end, {
    desc = "Starlite: search partial word",
})

map("n", "#", function()
    require("starlite").hash()
end, {
    desc = "Starlite: reverse word search",
})

map("n", "g#", function()
    require("starlite").g_hash()
end, {
    desc = "Starlite: reverse partial word search",
})

-- to jump over nearest closest pair
local closers = {
    ")", "]", "}", ">", "'", '"', "`", ",",
}

local function escape_pair()
    local line = vim.api.nvim_get_current_line()
    local row, col = unpack(vim.api.nvim_win_get_cursor(0))

    local after = line:sub(col + 1)
    local nearest = nil

    for _, closer in ipairs(closers) do
        local cur_index, _ = after:find(closer, 1, true)

        if cur_index and (not nearest or cur_index < nearest) then
            nearest = cur_index
        end
    end

    local target_col = nearest and (col + nearest) or (col + 1)

    target_col = math.min(target_col, #line)

    vim.api.nvim_win_set_cursor(0, {row, target_col})
end

map("i", "<C-l>", escape_pair, {
    desc = "Jump over closing character",
})

-- don't paste in select mode when press 'p'
map("s", "p", "p", {
    desc = "Insert p in Select Mode",
})

-- Open help for the keyword under the cursor
local function open_help()
	local cword = vim.fn.expand("<cword>")

        if cword == "" then
            vim.cmd("help")
            return
        end

	vim.cmd("help " .. vim.fn.fnameescape(cword))
end

map("n", "<C-h>", open_help, {
    desc = "Open help for keyword under cursor",
})

-- General buffer operations

map("n", "<leader>bd", "<cmd>bdelete<CR>", {
    desc = "Close current buffer",
})

-- General file operations

map("n", "<leader>fs", "<cmd>write<CR>", {
    desc = "Save current file",
})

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

-- Highlight the word under the cursor without jumping on the
-- first invocation. Subsequent invocations navigate matches
-- NOTE: self-implemented as a replacement to {"ironhouzi/starlite-nvim"} plugin
-- as the backward search was not working, all searches moved forward regardless

local function search_word(backward, whole_word)
    local word = vim.fn.expand("<cword>")

    if word == "" then
        return
    end

    -- Construct a literal search pattern
    local pattern = [[\V]] .. vim.fn.escape(word, [[\]])

    if whole_word then
        pattern = [[\<]] .. pattern .. [[\>]]
    end

    -- Determine whether this search is already active
    local active_search =
        vim.o.hlsearch
        and vim.v.hlsearch == 1
        and vim.fn.getreg("/") == pattern

    if active_search then
        -- Search explicitly in the requested direction
        local flags = backward and "b" or ""

        for _ = 1, vim.v.count1 do
            if vim.fn.search(pattern, flags) == 0 then
                break
            end
        end
    else
        -- Highlight the new pattern without moving the cursor
        vim.fn.setreg("/", pattern)
    end

    -- Preserve the correct direction for native n and N
    vim.v.searchforward = backward and 0 or 1

    -- Enable search highlighting
    vim.o.hlsearch = true
    vim.v.hlsearch = 1
end

map("n", "*", function()
    search_word(false, true)
end, {
    desc = "Search whole word forward",
})

map("n", "#", function()
    search_word(true, true)
end, {
    desc = "Search whole word backward",
})

map("n", "g*", function()
    search_word(false, false)
end, {
    desc = "Search partial word forward",
})

map("n", "g#", function()
    search_word(true, false)
end, {
    desc = "Search partial word backward",
})

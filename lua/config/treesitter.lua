-- Tree-sitter parser management and native neovim integration

local treesitter = require("nvim-treesitter")

-- Use the standard neovim data directory for parsers and queries
treesitter.setup({
    install_dir = vim.fn.stdpath("data") .. "/site",
})

-- Parsers used by this configuration
local parser_languages = {
    -- Systems / Firmware / Kernel
    "c",
    "cpp",
    "asm",
    "make",
    "bash",
    "devicetree",
    "kconfig",
    "linkerscript",

    -- Neovim config
    "lua",
    "vim",
    "vimdoc",

    -- General Development
    "python",
    "dockerfile",
    "yaml",
    "markdown",
    "markdown_inline",
}

treesitter.install(parser_languages)

-- enable native treesitter highlighting for selected filetypes
local highlight_filetypes = {
    "c",
    "cpp",
    "asm",
    "make",
    "automake",
    "sh",
    "bash",
    "dts",
    "kconfig",
    "ld",
    "lua",
    "vim",
    "help",
    "python",
    "dockerfile",
    "yaml",
    "markdown",
}

local highlight_group = vim.api.nvim_create_augroup(
    "user_treesitter_highlight",
    {clear = true }
)

vim.api.nvim_create_autocmd("FileType", {
    group = highlight_group,
    pattern = highlight_filetypes,
    desc = "Enable Tree-sitter highlighting",

    callback = function(event)
        local ok, err = pcall(vim.treesitter.start, event.buf)

        if not ok then
            -- a parser may still be installing during the first startup
            vim.notify_once(
                "Tree-sitter could not start for "
                .. vim.bo[event.buf].filetype
                .. ": "
                .. tostring(err),
                vim.log.levels.WARN,
                {
                    title = "Tree-sitter",
                }
            )
        end
    end,
})

-- incremental selection using neovim's native Tree-sitter API
--
-- gnn: Begin selecting the surrounding syntax node
-- Tab: Expand to the parent node
-- Shift-Tab: Shrink to the child node

vim.keymap.set("n", "gnn", function()
    vim.treesitter.select("parent", vim.v.count1)
end, {
    desc = "Tree-sitter: start incremental selection",
})

vim.keymap.set("x", "<Tab>", function()
    vim.treesitter.select("parent", vim.v.count1)
end, {
    desc = "Tree-sitter: expand selection",
})

vim.keymap.set("x", "<S-Tab>", function()
    vim.treesitter.select("child", vim.v.count1)
end, {
    desc = "Tree-sitter: shrink selection to child node",
})

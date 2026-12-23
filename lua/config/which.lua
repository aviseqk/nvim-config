local wk = require("which-key")

wk.setup({})

-- Logical groups for existing leader mappings
wk.add({
    { "<leader>b", group = "Buffers" },
    { "<leader>f", group = "Files" },
    { "<leader>g", group = "Git", mode = { "n", "x" } },
    { "<leader>h", group = "Harpooon" },
    { "<leader>l", group = "LSP" },
    { "<leader>s", group = "Search" },
})

require("nvim-window").setup({
    -- The characters available for hinting windows.
    chars = {"1", "2", "3", "4", "5", "6", "7", "8"},

    -- A group to use for overwriting the Normal highlight group in the floating
    -- window. This can be used to change the background color.
    normal_hl = "Normal",

    -- The border style to use for the floating window.
    border = "single"
})

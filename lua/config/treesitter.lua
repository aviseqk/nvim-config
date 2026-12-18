require"nvim-treesitter.config".setup ({
    ensure_installed = {
        -- Systems / Firmware / Kernel
        "c",
        "cpp",
        "asm",
        "make",
        "bash",
        "devicetree",
        "kconfig",
        "linkerscript",

        -- Neovim / config
        "lua", "vim", "vimdoc",

        -- General
        "dockerfile", "yaml", "markdown", "markdown_inline"
--	"cmake", "html",
--	"javascript", "json",
    }, -- one of "all", "maintained" (parsers with maintainers), or a list of languages
    ignore_install = {}, -- List of parsers to ignore installing
    highlight = {
        enable = true, -- false will disable the whole extension
        disable = {} -- list of language that will be disabled
    },
    incremental_selection = {
        enable = true,
        keymaps = {
            node_incremental = "<TAB>",
            node_decremental = "<S-TAB>"
        }
    },
    indent = {enable = true},
    autopairs = {{enable = true}},
    textobjects = {
        select = {
            enable = true,
            -- Automatically jump forward to textobj, similar to targets.vim
            lookahead = true,
            keymaps = {
                -- You can use the capture groups defined in textobjects.scm
                ["af"] = "@function.outer",
                ["if"] = "@function.inner",
                ["ac"] = "@class.outer",
                ["ic"] = "@class.inner",
                ["al"] = "@loop.outer",
                ["il"] = "@loop.inner",
                ["ib"] = "@block.inner",
                ["ab"] = "@block.outer",
                ["ir"] = "@parameter.inner",
                ["ar"] = "@parameter.outer"
            }
        }
    },
})

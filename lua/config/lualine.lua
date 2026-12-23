local lualine = require("lualine")

-- Display language servers attached to the current buffer
local function lsp_clients()
  local names = {}

  for _, client in ipairs(vim.lsp.get_clients({ bufnr = 0 })) do
    names[#names + 1] = client.name
  end

  table.sort(names)

  return table.concat(names, ", ")
end

lualine.setup({
  options = {
    icons_enabled = true,
    theme = "auto",

    globalstatus = false,

    section_separators = {
      left = "",
      right = "",
    },

    component_separators = {
      left = "",
      right = "",
    },
  },

  -- Active window statusline
  sections = {
    lualine_a = {"mode"},

    lualine_b = {
      "branch",
      {
        "diff",
        colored = true,
        symbols = {
          added = "+",
          modified = "~",
          removed = "-",
        },
      },
    },

    lualine_c = {
      {
        "filename",
        file_status = true,
        path = 1,
      },
    },

    lualine_x = {
      {
        "diagnostics",

        sources = { "nvim_diagnostic" },

        symbols = {
          error = " ",
          warn = " ",
          info = " ",
          hint = " ",
        },

        colored = true,
        update_in_insert = false,
        always_visible = false,
      },

      {
        lsp_clients,

        on_click = function()
          vim.cmd("LspContext")
        end,
      },

      "encoding",
      "filetype",
    },

    lualine_y = {"progress"},
    lualine_z = {"location"},
  },

  inactive_sections = {
    lualine_a = {},
    lualine_b = {},

    lualine_c = {
      {
        "filename",
        file_status = true,
        path = 1,
      },
    },

    lualine_x = {"location"},
    lualine_y = {},
    lualine_z = {},
  },

  tabline = {},
  winbar = {},
  inactive_winbar = {},

  extensions = {
    "fugitive",
    "nvim-tree",
    "quickfix",
    "toggleterm",
    "lazy",
    "mason",
  },
})

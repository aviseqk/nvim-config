local dashboard = require('dashboard')
local quotes = require('config.dashboard_quotes')

-- Select a quote once per Neovim startup.
-- Avoid changing Lua's shared random generator.
local footer = {}

if #quotes > 0 then
  local index = (vim.uv.hrtime() % #quotes) + 1
  local quote = quotes[index]

  footer = {
    "",
    "",
    "",
    "“" .. quote.text .. "”",
    "",
    "— " .. quote.author,
  }
end


dashboard.setup({
        theme = "hyper",

        hide = {
          statusline = true,
          tabline = true,
          winbar = true,
        },

        config = {
          week_header = {
            enable = true,
          },

          shortcut = {
            {
              icon = " ",
              desc = "Files",
              group = "Label",
              action = "Telescope find_files",
              key = "f",
            },

            {
              icon = "󰋚 ",
              desc = "Recent",
              group = "DiagnosticHint",
              action = "Telescope oldfiles",
              key = "r",
            },

            {
              icon = "󰉋 ",
              desc = "Workspaces",
              group = "Function",
              action = "Telescope workspaces",
              key = "w",
            },

            {
              icon = " ",
              desc = "Nvim",
              group = "Number",
              action = "lua require('telescope.builtin').find_files({ cwd = vim.fn.stdpath('config'), hidden = true })",
              key = "c",
            },

            {
              icon = " ",
              desc = "Config",
              group = "DiagnosticHint",
              action = "lua require('telescope.builtin').find_files({ cwd = vim.fn.expand('~/.config'), hidden = true })",
              key = "d",
            },

            {
              icon = "󰏗 ",
              desc = "Plugins",
              group = "@property",
              action = "Lazy",
              key = "l",
            },

          },

          -- Recently visited project directories
          project = {
            enable = true,
            limit = 5,
          },

          -- Most recently used files
          mru = {
            enable = true,
            limit = 8,
            cwd_only = false,
          },

          footer = footer,
        },
})

-- to keep the custom quote highlight readable across themes
local function set_footer_highlight()
  local color

  if vim.o.background == "light" then
    color = "#805a00"
  else
    color = "#ffff99"
  end

  vim.api.nvim_set_hl(0, "DashboardFooter", {
    fg = color,
    bold = true,
    italic = true,
  })
end

set_footer_highlight()

vim.api.nvim_create_autocmd("ColorScheme", {
  group = vim.api.nvim_create_augroup(
    "user_dashboard_highlights",
    { clear = true }
  ),
  desc = "Restore dashboard footer highlight",
  callback = set_footer_highlight,
})

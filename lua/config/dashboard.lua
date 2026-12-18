local dashboard = require('dashboard')
local quotes = require('config.dashboard_quotes')

math.randomseed(os.time())
local q = quotes[math.random(#quotes)]

local footer = { '', '', '', q.text, q.author }


dashboard.setup({
	-- config
        theme = 'hyper',
        config = {
          week_header = {
            enable = true,
          },
          shortcut = {
            { desc = '󰊳 Update', group = '@property', action = 'Lazy update', key = 'u' },
            {
              icon = ' ',
              icon_hl = '@variable',
              desc = 'Files',
              group = 'Label',
              action = 'Telescope find_files',
              key = 'f',
            },
            {
              desc = ' Apps',
              group = 'DiagnosticHint',
              action = 'Telescope app',
              key = 'a',
            },
            {
              desc = ' dotfiles',
              group = 'Number',
              action = 'Telescope dotfiles',
              key = 'd',
            },
          },
          footer = footer,
        },
})

-- Optional: set highlight for the footer
vim.api.nvim_set_hl(0, 'DashboardFooter', { fg = '#ffff99', italic = true })

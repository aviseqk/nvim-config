require("tokyonight").setup({
  style = "night", -- The theme comes in three styles, `storm`, a darker variant `night` and `day`
  transparent = false, -- Enable this to disable setting the background color
  terminal_colors = true, -- Configure the colors used when opening a `:terminal` in Neovim

  styles = {
    -- Style to be applied to different syntax groups
    comments = { italic = false },
    keywords = { italic = false },
    functions = {},
    variables = {},

    -- Background styles. Can be "dark", "transparent" or "normal"
    sidebars = "dark", -- style for sidebars, see below
    floats = "dark", -- style for floating windows
  },

  dim_inactive = false, -- dims inactive windows
  lualine_bold = false, -- When `true`, section headers in the lualine theme will be bold

  --- You can override specific color groups to use other groups or a hex color
  --- fucntion will be called with a ColorScheme table
  ---@param colors ColorScheme
  on_colors = function(colors)
	colors.border = colors.orange
	colors.hint = colors.orange
	colors.error = "#ff0000"
	colors.bg_dark = "#000000"
	colors.bg = "#000000"
	colors.bg_float = "#000000"
  end,
})

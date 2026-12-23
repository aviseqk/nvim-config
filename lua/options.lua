local opt = vim.opt

opt.background = "dark"

opt.clipboard = "unnamedplus"
opt.mouse = "a"

opt.wrap = false
opt.number = true
opt.relativenumber = true
opt.signcolumn = "yes:1"

opt.splitbelow = true
opt.splitright = true
opt.splitkeep = "screen"

opt.termguicolors = true

--Mode and cursor information are provided by Lualine plugin
opt.showmode = false
opt.ruler = false

-- Disable unused Neovim remote-plugin providers.
vim.g.loaded_perl_provider = 0
vim.g.loaded_ruby_provider = 0

-- Bootstrap lazy.nvim
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"

if not vim.uv.fs_stat(lazypath) then
  local output = vim.fn.system({
    "git",
    "clone",
    "--filter=blob:none",
    "https://github.com/folke/lazy.nvim.git",
    "--branch=stable", -- latest stable release
    lazypath,
  })

  if vim.v.shell_error ~= 0 then
    vim.fn.delete(lazypath, "rf")
    error("Failed to clone lazy.nvim:\n" .. output)
  end
end

vim.opt.rtp:prepend(lazypath)

-- Global leader keys
vim.g.mapleader = ' '
vim.g.maplocalleader = ' '

-- Disable netrw before plugin initialization
vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1

-- Core Neovim configuration (non-plugin related configs)
require("options")

-- Custom filetype detection
vim.filetype.add({
  extension = {
    S = "asm",
  },
})

-- Core editor mappings
-- Plugin-specific mappings live in their respective configurations
require("mappings")

-- Vim autocommands/autogroups
require("autocmds")

-- Initialize the plugin manager
require('lazy').setup("plugins", {
  rocks = {
    enabled = false,
  },
})

-- LSP and compilation environment inspection
require("lsp_context").setup()

-- Set favorite colorscheme
require("colorscheme")

-- Systems development environment
require("systems").setup()

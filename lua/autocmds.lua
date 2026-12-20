local function augroup(name)
  return vim.api.nvim_create_augroup(name, { clear = true })
end

-- Highlight on yank
vim.api.nvim_create_autocmd("TextYankPost", {
  group = augroup("highlight_yank"),
  desc = "Highlight yanked text",
  callback = function()
    vim.hl.hl_op()
  end,
})

-- always open help window on right vertical split
vim.api.nvim_create_autocmd("BufWinEnter", {
  group = augroup("vsplit_help"),
  desc = "Position help windows on the right",
  callback = function(event)
    if vim.bo[event.buf].filetype == "help" then
      vim.cmd("wincmd L")
    end
  end,
})

-- close some filetypes with <q>
vim.api.nvim_create_autocmd("FileType", {
  group = augroup("close_with_q"),
  pattern = {
    "diff",
    "git",
    "fugitive",
    "PlenaryTestPopup",
    "help",
    "lspinfo",
    "man",
    "notify",
    "qf",
    "query",
    "spectre_panel",
    "startuptime",
    "tsplayground",
    "neotest-output",
    "checkhealth",
    "neotest-summary",
    "neotest-output-panel",
  },
  desc = "Make utility buffers easy to close",
  callback = function(event)
    vim.bo[event.buf].buflisted = false
    vim.keymap.set("n", "q", "<cmd>close<CR>", {
      buffer = event.buf,
      silent = true,
      desc = "Close window"
    })
  end,
})

-- restore cursor to its last known position
vim.api.nvim_create_autocmd("BufReadPost", {
  group = augroup("last_loc"),
  desc = "Restore cursor position",
  callback = function(event)
    local buf = event.buf
    local filetype = vim.bo[buf].filetype

    if filetype == "gitcommit" or vim.b[buf].my_nvim_last_loc then
      return
    end

    vim.b[buf].my_nvim_last_loc = true

    local mark = vim.api.nvim_buf_get_mark(buf, '"')
    local line_count = vim.api.nvim_buf_line_count(buf)

    if mark[1] > 0 and mark[1] <= line_count then
      local win = vim.fn.bufwinid(buf)

      if win ~= -1 then
	pcall(vim.api.nvim_win_set_cursor, win, mark)
      end
    end
  end,
})

-- PR diff highlighting
local pr_diff_group = augroup("pr_diff")

-- restore highlight definitions after changing colorschemes
vim.api.nvim_create_autocmd("ColorScheme", {
	group = pr_diff_group,
	desc = "Restore PR diff highlight groups",
	callback = function()
	  vim.api.nvim_set_hl(0, "PRDiffAdd", {
	    fg = "#232634",
	    bg = "#a6da95"
	  })

	  vim.api.nvim_set_hl(0, "PRDiffDel", {
	    bg = "#e82424"
	  })
	end,
})

-- Syntax matches belong to patch-file buffers, not colorscheme events
vim.api.nvim_create_autocmd("BufReadPost", {
    group = pr_diff_group,
    pattern = "*patch.diff",
    desc = "Apply custom PR diff syntax",
    callback = function()
        vim.cmd.syntax(
            [[match PRDiffAdd /\v^[\\+]\((\\-\\-)|(\\@\\@ )|(\\+\\+)|(index )|(diff ))@!.\*/]]
        )

        vim.cmd.syntax(
            [[match PRDiffDel /\v^[\\-]\((\\-\\-)|(\\@\\@ )|(\\+\\+)|(index )|(diff ))@!.\*/]]
        )
    end,
})

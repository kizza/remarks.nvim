-- The box a remark is written in: a fixed height, because a review comment is usually one line and
-- occasionally a paragraph, and a window that resizes while you type is worse than either.
--
-- `Snacks.win` supplies it declaratively — border, title, footer and keymaps are options rather than
-- code. Without Snacks this falls back to `vim.ui.input`, which is single-line: a lesser experience,
-- but not a second window implementation to keep working.
local config = require("remarks.config")

local M = {}

local function snacks()
  local available, snacks_module = pcall(require, "snacks")
  return available and snacks_module.win and snacks_module or nil
end

local function compose(window, on_accept)
  local text = vim.trim(table.concat(vim.api.nvim_buf_get_lines(window.buf, 0, -1, false), "\n"))
  window:close()
  if text ~= "" then
    on_accept(text)
  end
end

-- `<CR>` means newline in insert mode and accept in normal mode, so prose and one-liners want the
-- same key and neither needs explaining. `text` is what the box opens with, for a remark that could not
-- be saved the first time.
function M.open(title, on_accept, text)
  local snacks_module = snacks()
  if not snacks_module then
    return vim.ui.input({ prompt = title .. ": ", default = text }, function(typed)
      if typed and vim.trim(typed) ~= "" then
        on_accept(vim.trim(typed))
      end
    end)
  end

  local window
  window = snacks_module.win({
    style = "float",
    title = " " .. title .. " ",
    title_pos = "left",
    footer = " Save (<CR>)   Cancel (q) ",
    footer_pos = "right",
    border = "rounded",
    height = config.options.window.height,
    width = config.options.window.width,
    enter = true,
    bo = { filetype = "markdown", buftype = "nofile" },
    -- `statuscolumn` is the only gutter that takes a literal, so it is what buys the left margin;
    -- `eol: ` keeps the cursor off the border on the right. Both are what `Snacks.win:add_padding`
    -- does, set here rather than called so the window opens padded instead of resizing into it.
    wo = {
      wrap = true,
      linebreak = true,
      number = false,
      relativenumber = false,
      signcolumn = "no",
      statuscolumn = " ",
      list = true,
      listchars = "eol: ",
    },
    keys = {
      accept = { "<CR>", function() compose(window, on_accept) end, mode = "n", desc = "Save remark" },
      accept_insert = { "<C-s>", function() compose(window, on_accept) end, mode = "i", desc = "Save remark" },
      -- `q` closes already: `Snacks.win` defines it, and a second entry for the same key is a
      -- duplicate rather than an override.
      cancel = { "<Esc><Esc>", function() window:close() end, mode = "n", desc = "Cancel" },
    },
  })

  if text then
    local lines = vim.split(text, "\n", { plain = true })
    vim.api.nvim_buf_set_lines(window.buf, 0, -1, false, lines)
    vim.api.nvim_win_set_cursor(window.win, { #lines, 0 })
  end
  vim.cmd("startinsert!") -- after the last character
  return window
end

return M

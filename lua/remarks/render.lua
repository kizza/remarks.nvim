-- Remarks drawn against their source, as virtual lines above the line they are about.
--
-- Deliberately quiet: no icons, no ids, no diagnostic colouring. A remark is an annotation in the
-- margin, and it should read like one. Highlight groups are defined as links so a colourscheme can
-- take them over without the plugin knowing anything about the palette.
local config = require("remarks.config")
local store = require("remarks.store")

local M = {}

local NAMESPACE = vim.api.nvim_create_namespace("remarks")

-- `╶` opens a remark that is only one line, where `╭` with no matching `╰` would look truncated.
local RAIL_SINGLE, RAIL_FIRST, RAIL_MIDDLE, RAIL_LAST = "╶", "╭", "│", "╰"

local HIGHLIGHTS = {
  RemarkText = "Comment",
  RemarkRail = "NonText",
  RemarkSign = "NonText",
  RemarkRange = "CursorLine",
  RemarkUncertain = "WarningMsg",
}

function M.setup()
  for group, fallback in pairs(HIGHLIGHTS) do
    vim.api.nvim_set_hl(0, group, { link = fallback, default = true })
  end
end

-- Wrapped by hand because virtual lines do not wrap themselves. Width comes from the window so a
-- remark reflows when the split does.
local function wrap(text, width)
  local wrapped = {}
  for _, paragraph in ipairs(vim.split(text, "\n", { plain = true })) do
    local line = ""
    for word in paragraph:gmatch("%S+") do
      if line == "" then
        line = word
      elseif #line + #word + 1 <= width then
        line = line .. " " .. word
      else
        table.insert(wrapped, line)
        line = word
      end
    end
    table.insert(wrapped, line)
  end
  return wrapped
end

local function rail_for(index, total)
  if total == 1 then
    return RAIL_SINGLE
  elseif index == 1 then
    return RAIL_FIRST
  elseif index == total then
    return RAIL_LAST
  end
  return RAIL_MIDDLE
end

local function virtual_lines(remark, indent, width, located)
  local rail_highlight = located and "RemarkRail" or "RemarkUncertain"
  local wrapped = wrap(remark.comment, width)
  local lines = {}

  for index, text in ipairs(wrapped) do
    table.insert(lines, {
      { indent,                           "RemarkText" },
      { rail_for(index, #wrapped) .. " ", rail_highlight },
      { text,                             "RemarkText" },
    })
  end

  return lines
end

function M.clear(buffer)
  vim.api.nvim_buf_clear_namespace(buffer, NAMESPACE, 0, -1)
end

-- Idempotent by construction: everything in the namespace goes, then the current remarks are drawn.
-- Refreshing twice looks exactly like refreshing once.
function M.draw(buffer, remarks)
  M.clear(buffer)

  local signs = config.options.signs
  local lines = vim.api.nvim_buf_get_lines(buffer, 0, -1, false)
  local window = vim.fn.bufwinid(buffer)
  local width = window ~= -1 and vim.api.nvim_win_get_width(window) or 80

  for _, remark in ipairs(remarks) do
    local line, located = store.locate(remark, lines)
    local span = remark.about.end_line - remark.about.line
    local last = math.min(line + span, #lines)
    local indent = (lines[line] or ""):match("^%s*") or ""

    vim.api.nvim_buf_set_extmark(buffer, NAMESPACE, line - 1, 0, {
      virt_lines = virtual_lines(remark, indent, math.max(width - #indent - 20, 30), located),
      virt_lines_above = true,
      sign_text = signs and (located and signs.located or signs.uncertain) or nil,
      sign_hl_group = signs and (located and "RemarkSign" or "RemarkUncertain") or nil,
    })

    for row = line, last do
      vim.api.nvim_buf_set_extmark(buffer, NAMESPACE, row - 1, 0, { line_hl_group = "RemarkRange" })
    end
  end
end

return M

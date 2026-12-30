-- What the plugin lets you change, which is deliberately almost nothing. A remark is marginalia:
-- the glyph in the gutter and the size of the box you write in are the two things a colourscheme
-- and a screen size can legitimately disagree about, and who is writing is the one thing only you
-- can say. Everything else — where remarks live, what the
-- commands are called, how a remark reads back — is the protocol, not a preference.
--
-- Colours are not here either: `render` defines its highlight groups as links, so a colourscheme
-- overrides them without the plugin knowing about the palette.
local store = require("remarks.store")

local M = {}

local DEFAULTS = {
  -- Who the remarks written in this editor are from. Nil takes the first word of git's `user.name`.
  author = nil,

  -- A colour emoji brings its own palette, so an unlocated remark needs a different glyph rather
  -- than a different colour. Two display cells is the most a sign may occupy.
  signs = {
    located = "🤔",
    uncertain = "❓",
  },

  -- The box a remark is written in. Fixed height, because a window that resizes while you type is
  -- worse than one that is occasionally too big. Fractional width is a share of the editor.
  window = {
    height = 5,
    width = 0.5,
  },
}

-- Populated at load so `render` and `author` work whether or not `setup` was ever called.
M.options = vim.deepcopy(DEFAULTS)

-- `signs = false` turns the gutter off entirely; anything else merges over the defaults, so
-- `signs = { uncertain = "?" }` keeps the located glyph.
function M.setup(options)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(DEFAULTS), options or {})

  if (options or {}).signs == false then
    M.options.signs = false
  end
end

function M.author(repository_root)
  if M.options.author then
    return M.options.author
  end

  local first_word = (store.user_name(repository_root) or ""):match("%S+")
  return first_word and vim.fn.tolower(first_word) or "human"
end

return M

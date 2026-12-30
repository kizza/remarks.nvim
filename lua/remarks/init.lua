-- Review comments attached to source, held in `.remarks/` where a coding agent can read them.
--
-- The editor is one UI over that state and never the authority on it: it reads the same files the
-- `remarks` CLI does, and every mutation is a whole-file write, so an agent resolving a remark while
-- you are looking at it simply makes the remark disappear.
local author = require("remarks.author")
local config = require("remarks.config")
local render = require("remarks.render")
local store = require("remarks.store")

local M = {}

-- One watcher per repository, kept until the editor exits. Buffers come and go; the directory they
-- all read from does not.
local watchers = {}
local refresh_timer

local function repository_for(buffer)
  local name = vim.api.nvim_buf_get_name(buffer)
  if name == "" or vim.bo[buffer].buftype ~= "" then
    return nil
  end

  local root = store.repository_root(vim.fs.dirname(name))
  if not root then
    return nil
  end
  return root, store.relative_file(root, vim.fs.normalize(name))
end

function M.refresh(buffer)
  buffer = buffer or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(buffer) then
    return
  end

  local root, relative_file = repository_for(buffer)
  if not root or not relative_file then
    return
  end

  render.draw(buffer, store.read(root, relative_file))
  M.watch(root)
end

function M.refresh_all()
  for _, window in ipairs(vim.api.nvim_list_wins()) do
    M.refresh(vim.api.nvim_win_get_buf(window))
  end
end

-- Any event at all means "something changed, draw it again" — FSEvents on macOS is not dependable
-- enough to reason about which file moved, and a full redraw of the visible buffers is cheap.
function M.watch(root)
  if watchers[root] then
    return
  end

  local directory = root .. "/" .. store.DIRECTORY
  vim.fn.mkdir(directory, "p")

  local watcher = vim.uv.new_fs_event()
  watchers[root] = watcher
  watcher:start(directory, { recursive = true }, function()
    if refresh_timer then
      refresh_timer:stop()
    end
    refresh_timer = vim.defer_fn(M.refresh_all, 100)
  end)
end

-- Captured from the buffer rather than from disk: the snapshot should record what the reviewer was
-- looking at. If the buffer is modified the snapshot will not match the file, and `locate` reports
-- that as uncertain — which is the honest answer.
function M.add(first_line, last_line)
  local buffer = vim.api.nvim_get_current_buf()
  local root, relative_file = repository_for(buffer)
  if not root or not relative_file then
    return vim.notify("Not a file inside a git repository", vim.log.levels.WARN, { title = "Remark" })
  end

  local lines = vim.api.nvim_buf_get_lines(buffer, 0, -1, false)
  local range = first_line == last_line and tostring(first_line) or ("%d-%d"):format(first_line, last_line)

  local title = ("Remark %s:%s"):format(vim.fs.basename(relative_file), range)

  local function save(comment)
    local saved, problem = pcall(store.add, root, {
      author = config.author(root),
      model = "human",
      comment = comment,
      about = {
        type = "code",
        file = relative_file,
        line = first_line,
        end_line = last_line,
        snapshot = vim.list_slice(lines, first_line, last_line),
      },
    })
    if not saved then
      vim.notify(problem, vim.log.levels.ERROR, { title = "Remark" })
      return author.open(title, save, comment)
    end
    M.refresh(buffer)
  end

  author.open(title, save)
end

local function remarks_at_cursor(buffer, root, relative_file)
  local cursor = vim.api.nvim_win_get_cursor(0)[1]
  local lines = vim.api.nvim_buf_get_lines(buffer, 0, -1, false)

  local found = {}
  for _, remark in ipairs(store.read(root, relative_file)) do
    local line = store.locate(remark, lines)
    if cursor >= line and cursor <= line + (remark.about.end_line - remark.about.line) then
      table.insert(found, remark)
    end
  end
  return found
end

function M.delete()
  local buffer = vim.api.nvim_get_current_buf()
  local root, relative_file = repository_for(buffer)
  if not root or not relative_file then
    return
  end

  local found = remarks_at_cursor(buffer, root, relative_file)
  if vim.tbl_isempty(found) then
    return vim.notify("No remark on this line", vim.log.levels.INFO, { title = "Remark" })
  end

  for _, remark in ipairs(found) do
    store.resolve(root, remark.id)
  end
  M.refresh(buffer)
end

-- The only remarks an editor can show, and so the only ones it lists or deletes.
local function code_remarks(root)
  return vim.tbl_filter(function(remark)
    return remark.about.type == "code"
  end, store.all(root))
end

-- Clearing the lot is the ordinary end of a review, so it takes no argument. It also cannot be
-- undone, which is why it asks — nothing removed from this side is archived.
function M.clear()
  local root = repository_for(vim.api.nvim_get_current_buf()) or store.repository_root()
  if not root then
    return
  end

  local remarks = code_remarks(root)
  local outstanding = #remarks
  if outstanding == 0 then
    return vim.notify("No remarks to clear", vim.log.levels.INFO, { title = "Remark" })
  end

  local prompt = ("Delete all %d remark%s?"):format(outstanding, outstanding == 1 and "" or "s")
  if vim.fn.confirm(prompt, "&Delete\n&Cancel", 2) ~= 1 then
    return
  end

  for _, remark in ipairs(remarks) do
    store.clear(root, remark.about.file)
  end
  M.refresh_all()
  vim.notify(("Cleared %d remark%s"):format(outstanding, outstanding == 1 and "" or "s"), vim.log.levels.INFO,
    { title = "Remark" })
end

-- The quickfix list is how a review reads back as a whole, across every file: `:Remarks` then
-- `]q`/`[q` walks them in place.
function M.quickfix()
  local root = repository_for(vim.api.nvim_get_current_buf()) or store.repository_root()
  if not root then
    return
  end

  local items = {}
  for _, remark in ipairs(code_remarks(root)) do
    local first = vim.split(remark.comment, "\n", { plain = true })[1]
    table.insert(items, {
      filename = root .. "/" .. remark.about.file,
      lnum = remark.about.line,
      text = first,
    })
  end

  vim.fn.setqflist({}, " ", { title = "Remarks", items = items })

  if vim.tbl_isempty(items) then
    return vim.notify("No outstanding remarks", vim.log.levels.INFO, { title = "Remark" })
  end
  vim.cmd("copen")
end

function M.setup(options)
  config.setup(options)
  render.setup()

  vim.api.nvim_create_user_command("Remark", function(command)
    M.add(command.line1, command.line2)
  end, { range = true, desc = "Write a remark against the line or selection" })

  vim.api.nvim_create_user_command("Remarks", M.quickfix, { desc = "Send every remark to the quickfix list" })
  vim.api.nvim_create_user_command("RemarkDelete", M.delete, { desc = "Delete the remark under the cursor" })
  vim.api.nvim_create_user_command("RemarkRefresh", M.refresh_all, { desc = "Redraw remarks from disk" })

  vim.api.nvim_create_user_command("RemarkClear", M.clear, { desc = "Delete every remark in the repository" })

  local group = vim.api.nvim_create_augroup("remarks", { clear = true })

  vim.api.nvim_create_autocmd({ "BufReadPost", "BufWinEnter" }, {
    group = group,
    callback = function(event)
      M.refresh(event.buf)
    end,
  })

  -- Returning from an agent's pane is the moment remarks are most likely to be stale, and the moment
  -- the source under them is too — `autoread` only reloads a buffer when something asks it to.
  vim.api.nvim_create_autocmd("FocusGained", {
    group = group,
    callback = function()
      vim.cmd("checktime")
      M.refresh_all()
    end,
  })

  -- Loading lazily means the buffers opened from the command line are already on screen by now, and
  -- they have missed their own `BufReadPost`.
  M.refresh_all()
end

return M

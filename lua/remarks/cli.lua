-- The agent's interface, run as `nvim -l` from the `remarks` wrapper on PATH. It shares `store.lua`
-- with the editor, so the two can never disagree about the format.
--
-- There is one lifecycle state: a remark exists until it is deleted. `list` is therefore also the
-- list of outstanding remarks, and `resolve` is a delete that happens to be addressed by id.
--
-- Everything removed through here is archived on its way out. This is the agent's interface, so a
-- remark leaving through it was addressed rather than withdrawn.
local archive = require("remarks.archive")
local store = require("remarks.store")

local M = {}

local USAGE = [[
remarks — review comments the editor and coding agents both read

  remarks add <file>:<line>[-<end>] [text]   create a remark (text on stdin if omitted)
  remarks list [--file <path>] [--json]      every outstanding remark
  remarks show <id> [--json]                 one remark in full
  remarks resolve <id>                       delete a remark, by id or unique prefix
  remarks clear [--file <path>]              delete every remark, or every one in a file
]]

-- `print` in `nvim -l` goes through the message system, which headless Neovim writes to stderr — so
-- a piped `remarks list --json` would arrive empty. Everything the caller is meant to read goes to
-- stdout directly.
local function write(line)
  io.stdout:write(line .. "\n")
end

local function fail(message)
  io.stderr:write(message .. "\n")
  os.exit(1)
end

local function repository_root()
  return store.repository_root() or fail("not inside a git repository")
end

local function read_lines(path)
  local descriptor = io.open(path, "r")
  if not descriptor then
    return nil
  end
  local lines = {}
  for line in descriptor:lines() do
    table.insert(lines, line)
  end
  descriptor:close()
  return lines
end

-- Both the recorded line and where the remark actually points now, so an agent acting on stale
-- coordinates has to ignore the answer rather than merely fail to ask.
local function located(root, remark)
  local lines = read_lines(root .. "/" .. remark.file)
  if not lines then
    return vim.tbl_extend("force", remark, { current_line = nil, located = false, missing = true })
  end

  local line, found = store.locate(remark, lines)
  return vim.tbl_extend("force", remark, { current_line = line, located = found })
end

local function write_json(value)
  write(vim.json.encode(value))
end

local function write_remark(remark)
  local range = remark.line == remark.end_line and tostring(remark.line)
    or ("%d-%d"):format(remark.line, remark.end_line)

  local moved = ""
  if remark.missing then
    moved = "  (file is gone)"
  elseif not remark.located then
    moved = "  (source has changed — line is a hint)"
  elseif remark.current_line ~= remark.line then
    moved = ("  (now line %d)"):format(remark.current_line)
  end

  write(("%s  %s:%s%s"):format(remark.id, remark.file, range, moved))
  for _, line in ipairs(vim.split(remark.comment, "\n", { plain = true })) do
    write("    " .. line)
  end
end

local function flags(arguments)
  local options, positional = {}, {}
  local index = 1
  while index <= #arguments do
    local argument = arguments[index]
    if argument == "--json" then
      options.json = true
    elseif argument == "--file" then
      index = index + 1
      options.file = arguments[index]
    else
      table.insert(positional, argument)
    end
    index = index + 1
  end
  return options, positional
end

local commands = {}

function commands.add(arguments)
  local _, positional = flags(arguments)
  local target = positional[1] or fail("usage: remarks add <file>:<line>[-<end>] [text]")

  local file, first, last = target:match("^(.-):(%d+)%-(%d+)$")
  if not file then
    file, first = target:match("^(.-):(%d+)$")
    last = first
  end
  if not file then
    fail("expected <file>:<line> or <file>:<line>-<end>, got `" .. target .. "`")
  end

  local comment = positional[2] or io.read("*a")
  if not comment or vim.trim(comment) == "" then
    fail("a remark needs some text")
  end

  local root = repository_root()
  local lines = read_lines(root .. "/" .. file) or fail("no such file: " .. file)
  local first_line, last_line = tonumber(first), tonumber(last)
  if first_line > #lines then
    fail(("%s has %d lines, so there is no line %d"):format(file, #lines, first_line))
  end

  local remark = store.add(root, {
    file = file,
    line = first_line,
    end_line = last_line,
    comment = vim.trim(comment),
    snapshot = vim.list_slice(lines, first_line, last_line),
  })

  write(("%s  %s:%s"):format(remark.id, remark.file, first))
end

function commands.list(arguments)
  local options = flags(arguments)
  local root = repository_root()

  local remarks = {}
  for _, remark in ipairs(store.all(root)) do
    if not options.file or remark.file == options.file then
      table.insert(remarks, located(root, remark))
    end
  end

  if options.json then
    return write_json(remarks)
  end

  if vim.tbl_isempty(remarks) then
    return write("No outstanding remarks")
  end
  for _, remark in ipairs(remarks) do
    write_remark(remark)
  end
end

function commands.show(arguments)
  local options, positional = flags(arguments)
  local root = repository_root()

  local remark, problem = store.find(root, positional[1] or fail("usage: remarks show <id>"))
  if not remark then
    fail(problem)
  end

  remark = located(root, remark)
  if options.json then
    return write_json(remark)
  end
  write_remark(remark)
end

function commands.resolve(arguments)
  local _, positional = flags(arguments)
  local root = repository_root()

  local remark, problem = store.resolve(root, positional[1] or fail("usage: remarks resolve <id>"))
  if not remark then
    fail(problem)
  end

  archive.record(root, { remark })
  write(("resolved %s  %s:%d"):format(remark.id, remark.file, remark.line))
end

function commands.clear(arguments)
  local options = flags(arguments)
  local root = repository_root()

  local cleared = store.clear(root, options.file)

  archive.record(root, cleared)
  write(("cleared %d remark%s"):format(#cleared, #cleared == 1 and "" or "s"))
end

function M.main(arguments)
  local name = arguments[1]
  if not name or name == "--help" or name == "-h" then
    io.write(USAGE)
    os.exit(name and 0 or 1)
  end

  local command = commands[name] or fail("unknown command `" .. name .. "`\n" .. USAGE)
  command(vim.list_slice(arguments, 2))
end

return M

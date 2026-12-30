-- The agent's interface, run as `nvim -l` from the `remarks` wrapper on PATH. It shares `store.lua`
-- with the editor, so the two can never disagree about the format.
--
-- There is one lifecycle state: a remark exists until it is deleted. `list` is therefore also the
-- list of outstanding remarks, and `resolve` is a delete that says how the remark was answered.
--
-- Everything removed through here is archived on its way out. This is the agent's interface, so a
-- remark leaving through it was addressed rather than withdrawn.
local archive = require("remarks.archive")
local credentials = require("remarks.credentials")
local store = require("remarks.store")

local M = {}

local USAGE = [[
remarks — review comments the editor and coding agents both read

  remarks add <file>:<line>[-<end>] [text]             a remark on code
  remarks add --about pr --number N [text]             on a pull request
  remarks add --about commit [--commit SHA] [text]     on a commit, HEAD unless given
  remarks add --about project --url URL [text]         on a project, inside a repository or not
      --author NAME      who said it (default: agent)
      --model NAME       the model that said it, or `human`
      --snapshot TEXT    what prompted it, in one line; a remark on code quotes the file instead
      text is read from stdin if omitted

  remarks list [--file PATH] [--json]                  every outstanding remark
  remarks show <id> [--json]                           one remark in full
  remarks resolve <id> --with TYPE [message]           archive a remark, by id or unique prefix
  remarks clear [--file PATH] --with TYPE [message]    archive every remark, or every one in a file
      TYPE is changed, answered, declined (needs a message) or stale

  remarks archived [--author NAME] [--since YYYY-MM-DD] [--repository NAME] [--number N] [--json]
      every resolved remark; --author unknown selects those with no author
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

-- A remark on a project may be made from anywhere. Outside a repository it waits beside the archive,
-- in one place whatever the directory.
local function repository_or_shared_root()
  local root = store.repository_root()
  if root then
    return root
  end

  store.ensure_directory(archive.directory(), tonumber("700", 8))
  return archive.directory()
end

-- Outside a repository, only what is there to be found is answered for: a mistyped path must not read
-- as a finished review, nor a prefix reach a remark made from somewhere else.
local function outstanding_root(identifier)
  local root = store.repository_root()
  if root then
    return root
  end

  for _, remark in ipairs(store.all(archive.directory())) do
    if not identifier or remark.id == identifier then
      return archive.directory()
    end
  end
  fail("not inside a git repository")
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
-- coordinates has to ignore the answer rather than merely fail to ask. Both stay at the top level:
-- `about` is what was recorded, and these are worked out on reading.
local function located(root, remark)
  if remark.about.type ~= "code" then
    return remark
  end

  local lines = read_lines(root .. "/" .. remark.about.file)
  if not lines then
    return vim.tbl_extend("force", remark, { current_line = nil, located = false, missing = true })
  end

  local line, found = store.locate(remark, lines)
  return vim.tbl_extend("force", remark, { current_line = line, located = found })
end

local function write_json(value)
  write(vim.json.encode(value))
end

local function subject(about)
  if about.type == "code" then
    local range = about.line == about.end_line and tostring(about.line)
      or ("%d-%d"):format(about.line, about.end_line)
    return ("%s:%s"):format(about.file, range)
  end

  return ("%s %s"):format(about.type, about.number or about.url or about.commit)
end

local function drift(remark)
  if remark.about.type ~= "code" then
    return ""
  elseif remark.missing then
    return "  (file is gone)"
  elseif not remark.located then
    return "  (source has changed — line is a hint)"
  elseif remark.current_line ~= remark.about.line then
    return ("  (now line %d)"):format(remark.current_line)
  end
  return ""
end

-- Source can be read where it stands; what prompted any other remark is only in the remark.
local function write_body(remark)
  if remark.about.type ~= "code" and remark.about.snapshot then
    write("    > " .. table.concat(remark.about.snapshot, " "))
  end
  for _, line in ipairs(vim.split(remark.comment, "\n", { plain = true })) do
    write("    " .. line)
  end
end

local UNKNOWN_AUTHOR = "unknown"

local function write_remark(remark)
  local author = remark.author or UNKNOWN_AUTHOR
  write(("%s  %s  %s%s"):format(remark.id, author, subject(remark.about), drift(remark)))
  write_body(remark)
end

local function write_archived(record)
  local fields = { record.id, (record.created_at or ""):sub(1, 10), record.author or UNKNOWN_AUTHOR }
  if record.about.repository then
    table.insert(fields, record.about.repository)
  end
  table.insert(fields, subject(record.about))

  local resolution = record.resolution
  if resolution then
    table.insert(fields, resolution.type .. (resolution.message and ": " .. resolution.message or ""))
  end

  write(table.concat(fields, "  "))
  write_body(record)
end

-- An argument that looks like a flag and is not one of the command's own is refused: read as text, a
-- mistyped `--author` would be recorded as the remark.
local function flags(arguments, accepted)
  local options, positional = {}, {}
  local index = 1
  while index <= #arguments do
    local argument = arguments[index]
    local name = argument:match("^%-%-(%a[%w-]*)$")

    if name and not vim.list_contains(accepted, name) then
      fail(("unknown option --%s"):format(name))
    elseif argument:match("^%-%-%a[%w-]*=%S*$") then
      fail("options take their value as the next argument: --option value")
    elseif name == "json" then
      options.json = true
    elseif name then
      index = index + 1
      options[name] = arguments[index]
      if not options[name] or vim.trim(options[name]) == "" then
        fail(("--%s needs a value"):format(name))
      end
    else
      table.insert(positional, argument)
    end
    index = index + 1
  end

  if options.number then
    options.number = options.number:match("^%d+$") and tonumber(options.number) or fail("--number takes a number")
  end
  return options, positional
end

local function refuse_credentials(texts)
  for _, text in ipairs(texts) do
    local kind = credentials.kind(text)
    if kind then
      fail(
        ("refused: the text or the source it quotes looks like %s. "):format(kind)
          .. "Remarks are kept, so describe it instead, or remark on a line that does not include it"
      )
    end
  end
end

local ABOUT_TYPES = {
  code = "code",
  commit = "commit",
  pr = "pull request",
  ["pull request"] = "pull request",
  project = "project",
}

-- The options only one type of remark can use, so that a misplaced one is reported, not dropped.
local ABOUT_OPTIONS = { number = "pull request", commit = "commit", url = "project" }

local function about_type(options)
  local type_name = ABOUT_TYPES[options.about or "code"] or fail("--about takes pr, commit or project")

  for option, owner in pairs(ABOUT_OPTIONS) do
    if options[option] and type_name ~= owner then
      fail(("--%s belongs with --about %s"):format(option, owner == "pull request" and "pr" or owner))
    end
  end
  if type_name == "code" and options.snapshot then
    fail("a code remark takes its snapshot from the file")
  end
  return type_name
end

local function about_code(root, target)
  local file, first, last = target:match("^(.-):(%d+)%-(%d+)$")
  if not file then
    file, first = target:match("^(.-):(%d+)$")
    last = first
  end
  if not file then
    fail("expected <file>:<line> or <file>:<line>-<end>, or --about pr, commit or project")
  end

  if file == store.GENERAL then
    fail("`general` is where remarks with no file are kept, so a file of that name cannot be remarked on")
  end

  local lines = read_lines(root .. "/" .. file) or fail("no such file: " .. file)
  local first_line, last_line = tonumber(first), tonumber(last)
  if first_line > #lines then
    fail(("%s has %d lines, so there is no line %d"):format(file, #lines, first_line))
  end

  return {
    type = "code",
    file = file,
    line = first_line,
    end_line = last_line,
    snapshot = vim.list_slice(lines, first_line, last_line),
  }
end

local function about_commit(root, options)
  local revision = store.commit_revision(root, options.commit or "HEAD") or fail("no such commit in this repository")
  return {
    type = "commit",
    commit = revision,
    snapshot = { options.snapshot or store.commit_subject(root, revision) or "" },
  }
end

local function about_pull_request(options)
  return {
    type = "pull request",
    number = options.number
      or fail("--about pr needs --number: before there is a pull request, remark on a commit or a line"),
    snapshot = options.snapshot and { options.snapshot },
  }
end

local function about_project(options)
  return {
    type = "project",
    url = options.url or fail("a remark about a project needs --url"),
    snapshot = options.snapshot and { options.snapshot },
  }
end

local function about_for(type_name, root, options, target)
  if type_name == "code" then
    return about_code(root, target)
  elseif type_name == "commit" then
    return about_commit(root, options)
  elseif type_name == "pull request" then
    return about_pull_request(options)
  end
  return about_project(options)
end

local RESOLUTIONS = { "changed", "answered", "declined", "stale" }

local function resolution_for(options, message)
  if not vim.list_contains(RESOLUTIONS, options.with) then
    fail("say how it was resolved: --with changed, answered, declined or stale")
  end

  message = vim.trim(message or "")
  if options.with == "declined" and message == "" then
    fail("declining a remark needs a message saying why")
  end
  refuse_credentials({ message })
  return { type = options.with, message = message ~= "" and message or nil }
end

local commands = {}

function commands.add(arguments)
  local options, positional = flags(arguments, {
    "about",
    "author",
    "commit",
    "model",
    "number",
    "snapshot",
    "url",
  })
  local type_name = about_type(options)
  local target
  if type_name == "code" then
    target = table.remove(positional, 1) or fail("usage: remarks add <file>:<line> [text]")
  end
  if #positional > 1 then
    fail("too many arguments: quote the text, and leave out <file>:<line> with --about")
  end

  if options.snapshot then
    options.snapshot = vim.trim(options.snapshot):gsub("%s+", " ")
  end
  refuse_credentials({ target or "", options.url or "" })

  local root = type_name == "project" and repository_or_shared_root() or repository_root()
  local about = about_for(type_name, root, options, target)

  local comment = vim.trim(positional[1] or io.read("*a") or "")
  if comment == "" then
    fail("a remark needs some text")
  end
  refuse_credentials({ comment, table.concat(about.snapshot or {}, "\n") })

  local remark = store.add(root, {
    author = options.author or "agent",
    model = options.model,
    comment = comment,
    about = about,
  })

  write(("%s  %s"):format(remark.id, subject(remark.about)))
end

function commands.list(arguments)
  local options = flags(arguments, { "file", "json" })
  local root = outstanding_root()
  if root == archive.directory() then
    io.stderr:write("not inside a git repository: listing the remarks made outside one\n")
  end

  local remarks = {}
  for _, remark in ipairs(store.all(root)) do
    if not options.file or remark.about.file == options.file then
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
  local options, positional = flags(arguments, { "json" })
  local identifier = positional[1] or fail("usage: remarks show <id>")
  local root = outstanding_root(identifier)

  local remark, problem = store.find(root, identifier)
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
  local options, positional = flags(arguments, { "with" })
  local identifier = positional[1] or fail("usage: remarks resolve <id> --with TYPE [message]")
  local resolution = resolution_for(options, positional[2])
  local root = outstanding_root(identifier)

  local remark, problem = store.resolve(root, identifier)
  if not remark then
    fail(problem)
  end

  archive.record(root, { remark }, resolution)
  write(("resolved %s  %s  %s"):format(remark.id, subject(remark.about), resolution.type))
end

function commands.clear(arguments)
  local options, positional = flags(arguments, { "file", "with" })
  local resolution = resolution_for(options, positional[1])
  local root = repository_root()

  local cleared = store.clear(root, options.file)

  archive.record(root, cleared, resolution)
  write(("cleared %d remark%s"):format(#cleared, #cleared == 1 and "" or "s"))
end

-- A remark is dated by when it was resolved, because that is when it reached the archive: one written
-- before `--since` and resolved after it has not been read yet.
local function archived_on(record)
  return (record.resolution and record.resolution.at or record.created_at or ""):sub(1, 10)
end

local function selected(record, options)
  return (not options.author or (record.author or UNKNOWN_AUTHOR) == options.author)
    and (not options.since or archived_on(record) >= options.since)
    and (not options.repository or record.about.repository == options.repository)
    and (not options.number or record.about.number == options.number)
end

function commands.archived(arguments)
  local options = flags(arguments, { "author", "json", "number", "repository", "since" })
  if options.since and not options.since:match("^%d%d%d%d%-%d%d%-%d%d$") then
    fail("--since takes a date: YYYY-MM-DD")
  end

  local records = vim.tbl_filter(function(record)
    return selected(record, options)
  end, archive.all())

  if options.json then
    return write_json(records)
  end

  if vim.tbl_isempty(records) then
    return write("No archived remarks")
  end
  for _, record in ipairs(records) do
    write_archived(record)
  end
end

function M.main(arguments)
  local name = arguments[1]
  if not name or name == "--help" or name == "-h" then
    io.write(USAGE)
    os.exit(name and 0 or 1)
  end

  local command = commands[name] or fail("unknown command `" .. name .. "`\n" .. USAGE)
  local succeeded, problem = pcall(command, vim.list_slice(arguments, 2))
  if not succeeded then
    fail(problem)
  end
end

return M

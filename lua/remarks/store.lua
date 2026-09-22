-- Remarks on disk, and the only code in the project that reads or writes them. The editor requires
-- this module directly; the CLI reaches the same functions through `nvim -l`, so the two sides agree
-- about the format by construction rather than by keeping two implementations in step.
--
-- One JSON file per source file, at the matching path under `.remarks/`, holding an array with one
-- remark per line — compact enough to write without a pretty-printer, laid out so the file still
-- reads when you cat it.
local M = {}

M.DIRECTORY = ".remarks"

local function git_output(repository_root, ...)
  local completed = vim.system({ "git", ... }, { text = true, cwd = repository_root }):wait()
  if completed.code ~= 0 then
    return nil
  end
  return vim.trim(completed.stdout or "")
end

local function read_file(path)
  local descriptor = io.open(path, "r")
  if not descriptor then
    return nil
  end
  local contents = descriptor:read("*a")
  descriptor:close()
  return contents
end

-- The worktree root, not the common git directory: a worktree is reviewing its own branch, so it
-- keeps its own remarks.
function M.repository_root(directory)
  return git_output(directory or vim.uv.cwd(), "rev-parse", "--show-toplevel")
end

-- The commit a remark is made against. During a `git review-commits` walk HEAD is the commit under
-- the knife, so this binds the remark to it for free.
function M.head_revision(repository_root)
  return git_output(repository_root, "rev-parse", "--short", "HEAD")
end

-- The branch the remark belongs to. An interactive rebase leaves HEAD detached, so `symbolic-ref`
-- fails exactly when the reviewer is deepest in the work — the rebase's own `head-name` is the name
-- they would still give it, and `--git-path` finds that file in a linked worktree too.
function M.branch_name(repository_root)
  local checked_out = git_output(repository_root, "symbolic-ref", "--quiet", "--short", "HEAD")
  if checked_out and checked_out ~= "" then
    return checked_out
  end

  local path = git_output(repository_root, "rev-parse", "--git-path", "rebase-merge/head-name")
  if not path then
    return nil
  end
  if path:sub(1, 1) ~= "/" then
    path = repository_root .. "/" .. path
  end

  local head_name = read_file(path)
  if not head_name then
    return nil
  end
  return (vim.trim(head_name):gsub("^refs/heads/", ""))
end

-- The project a remark was written against, not the checkout it was written in: six worktrees of one
-- project archive under one name. Only the archive needs this — a remark inside `.remarks/` is
-- already in the repository it belongs to.
function M.repository_name(repository_root)
  local origin = git_output(repository_root, "config", "--get", "remote.origin.url")
  if origin and origin ~= "" then
    return (vim.fs.basename(origin):gsub("%.git$", ""))
  end
  return vim.fs.basename(repository_root)
end

function M.storage_path(repository_root, relative_file)
  return repository_root .. "/" .. M.DIRECTORY .. "/" .. relative_file .. ".json"
end

-- Nil for anything outside the repository, which is how the editor decides a buffer is not reviewable.
function M.relative_file(repository_root, absolute_path)
  local prefix = repository_root .. "/"
  if absolute_path:sub(1, #prefix) ~= prefix then
    return nil
  end
  return absolute_path:sub(#prefix + 1)
end

function M.read(repository_root, relative_file)
  local contents = read_file(M.storage_path(repository_root, relative_file))
  if not contents or vim.trim(contents) == "" then
    return {}
  end

  local decoded_successfully, decoded = pcall(vim.json.decode, contents)
  if not decoded_successfully or type(decoded) ~= "table" then
    return {}
  end
  return vim.tbl_filter(M.recognised, decoded)
end

-- The fields every reader goes on to use without checking. An entry missing one is not migrated
-- and not an error: the format has moved before and will again, and a stale remark left on disk
-- should cost nothing more than being ignored.
function M.recognised(remark)
  return type(remark) == "table"
    and type(remark.comment) == "string"
    and type(remark.line) == "number"
    and type(remark.end_line) == "number"
end

-- Encoded field by field rather than handed to `vim.json.encode` whole, because a Lua table has no
-- order and this file is meant to be read: id and location first, prose after.
local FIELD_ORDER = {
  "id",
  "repository",
  "file",
  "line",
  "end_line",
  "branch",
  "commit",
  "created_at",
  "comment",
  "snapshot",
}

-- `vim.json.encode` passes a byte that is not valid UTF-8 straight through, so a remark quoting a
-- latin-1 source line would write a file Neovim reads back happily and `jq` refuses. The sequences
-- RFC 3629 allows, longest first; anything else is a byte standing on its own.
local UTF8_SEQUENCES = {
  "^[\194-\223][\128-\191]",
  "^\224[\160-\191][\128-\191]",
  "^[\225-\236][\128-\191][\128-\191]",
  "^\237[\128-\159][\128-\191]",
  "^[\238-\239][\128-\191][\128-\191]",
  "^\240[\144-\191][\128-\191][\128-\191]",
  "^[\241-\243][\128-\191][\128-\191][\128-\191]",
  "^\244[\128-\143][\128-\191][\128-\191]",
}

local REPLACEMENT_CHARACTER = "\239\191\189"

-- Repaired rather than refused: a remark against a file that is not UTF-8 is still a remark, and one
-- unrepresentable byte is a smaller loss than the whole thing. A repaired snapshot no longer matches
-- the source it came from, so such a remark draws as uncertain — which is the honest answer.
local function utf8_safe(value)
  if type(value) ~= "string" or not value:find("[\128-\255]") then
    return value
  end

  local repaired, index = {}, 1
  while index <= #value do
    if value:byte(index) < 128 then
      table.insert(repaired, value:sub(index, index))
      index = index + 1
    else
      local sequence
      for _, pattern in ipairs(UTF8_SEQUENCES) do
        sequence = value:match(pattern, index)
        if sequence then
          break
        end
      end

      table.insert(repaired, sequence or REPLACEMENT_CHARACTER)
      index = index + (sequence and #sequence or 1)
    end
  end

  return table.concat(repaired)
end

local function sanitised(value)
  if type(value) == "table" then
    return vim.tbl_map(utf8_safe, value)
  end
  return utf8_safe(value)
end

-- Exported because the archive writes the same shape to a different file, and one encoder is what
-- keeps the two formats from drifting.
function M.encode(remark)
  local fields = {}
  for _, name in ipairs(FIELD_ORDER) do
    if remark[name] ~= nil then
      table.insert(fields, ('"%s":%s'):format(name, vim.json.encode(sanitised(remark[name]))))
    end
  end
  return "{" .. table.concat(fields, ",") .. "}"
end

-- Written whole, and the file removed once its last remark goes, so an empty `.remarks/` means an
-- empty review rather than a tree of husks.
function M.write(repository_root, relative_file, remarks)
  local path = M.storage_path(repository_root, relative_file)

  if vim.tbl_isempty(remarks) then
    os.remove(path)
    M.prune(repository_root, vim.fs.dirname(path))
    return
  end

  vim.fn.mkdir(vim.fs.dirname(path), "p")

  local lines = {}
  for _, remark in ipairs(remarks) do
    table.insert(lines, "  " .. M.encode(remark))
  end

  local descriptor = assert(io.open(path, "w"))
  descriptor:write("[\n" .. table.concat(lines, ",\n") .. "\n]\n")
  descriptor:close()
end

-- Walks back up towards `.remarks/` removing directories as they empty, and stops at the first one
-- that still holds something.
function M.prune(repository_root, directory)
  local ceiling = repository_root .. "/" .. M.DIRECTORY
  while #directory > #ceiling and directory:sub(1, #ceiling) == ceiling do
    if not vim.uv.fs_rmdir(directory) then
      return
    end
    directory = vim.fs.dirname(directory)
  end
end

-- Every remark in the repository, each carrying the relative file it belongs to. There is only one
-- state, so this is also the list of outstanding remarks.
function M.all(repository_root)
  local root = repository_root .. "/" .. M.DIRECTORY
  local remarks = {}

  for name, kind in vim.fs.dir(root, { depth = 32 }) do
    if kind == "file" and name:sub(-5) == ".json" then
      local relative_file = name:sub(1, -6)
      for _, remark in ipairs(M.read(repository_root, relative_file)) do
        table.insert(remarks, remark)
      end
    end
  end

  table.sort(remarks, function(left, right)
    if left.file == right.file then
      return left.line < right.line
    end
    return left.file < right.file
  end)

  return remarks
end

local function generate_identifier()
  return ("%06x"):format(math.random(0, 16 ^ 6 - 1))
end

function M.add(repository_root, attributes)
  math.randomseed(vim.uv.hrtime())

  local remarks = M.read(repository_root, attributes.file)
  local taken = {}
  for _, remark in ipairs(remarks) do
    taken[remark.id] = true
  end

  local identifier = generate_identifier()
  while taken[identifier] do
    identifier = generate_identifier()
  end

  local remark = {
    id = identifier,
    file = attributes.file,
    line = attributes.line,
    end_line = attributes.end_line or attributes.line,
    branch = M.branch_name(repository_root),
    commit = M.head_revision(repository_root),
    created_at = os.date("!%Y-%m-%dT%H:%M:%SZ"),
    comment = attributes.comment,
    snapshot = attributes.snapshot,
  }

  table.insert(remarks, remark)
  table.sort(remarks, function(left, right)
    return left.line < right.line
  end)
  M.write(repository_root, attributes.file, remarks)

  return remark
end

-- Prefix matching, so a remark can be resolved by the first few characters of its id. Ambiguity is
-- reported rather than guessed at.
function M.find(repository_root, identifier)
  local matches = {}
  for _, remark in ipairs(M.all(repository_root)) do
    if remark.id == identifier then
      return remark
    end
    if remark.id:sub(1, #identifier) == identifier then
      table.insert(matches, remark)
    end
  end

  if #matches == 1 then
    return matches[1]
  end
  if #matches > 1 then
    return nil, ("`%s` matches %d remarks"):format(identifier, #matches)
  end
  return nil, ("no remark matching `%s`"):format(identifier)
end

function M.resolve(repository_root, identifier)
  local remark, problem = M.find(repository_root, identifier)
  if not remark then
    return nil, problem
  end

  local remaining = {}
  for _, candidate in ipairs(M.read(repository_root, remark.file)) do
    if candidate.id ~= remark.id then
      table.insert(remaining, candidate)
    end
  end
  M.write(repository_root, remark.file, remaining)

  return remark
end

-- Returns the remarks it removed rather than a count of them: the caller wants to know what it just
-- destroyed, and everything a count can answer the list answers too.
function M.clear(repository_root, relative_file)
  local files = relative_file and { relative_file } or M.files(repository_root)

  local cleared = {}
  for _, file in ipairs(files) do
    for _, remark in ipairs(M.read(repository_root, file)) do
      table.insert(cleared, remark)
    end
    M.write(repository_root, file, {})
  end
  return cleared
end

function M.files(repository_root)
  local root = repository_root .. "/" .. M.DIRECTORY
  local files = {}
  for name, kind in vim.fs.dir(root, { depth = 32 }) do
    if kind == "file" and name:sub(-5) == ".json" then
      table.insert(files, name:sub(1, -6))
    end
  end
  return files
end

local function matches_at(lines, row, snapshot)
  for offset, snapshot_line in ipairs(snapshot) do
    if lines[row + offset - 1] ~= snapshot_line then
      return false
    end
  end
  return true
end

-- Where the remark points *now*. The recorded line is a hint: the agent edits these files between
-- the remark being written and being read, so rendering at the stored line would quietly annotate
-- the wrong code. The snapshot is what the reviewer was actually looking at, so the nearest place it
-- still appears wins. Nothing matching is reported rather than hidden — an uncertain remark is drawn
-- differently instead of lying about where it belongs.
function M.locate(remark, lines)
  local snapshot = remark.snapshot
  if not snapshot or #snapshot == 0 then
    return remark.line, false
  end

  local nearest, nearest_distance = nil, math.huge
  for row = 1, #lines - #snapshot + 1 do
    if matches_at(lines, row, snapshot) then
      local distance = math.abs(row - remark.line)
      if distance < nearest_distance then
        nearest, nearest_distance = row, distance
      end
    end
  end

  if not nearest then
    return remark.line, false
  end
  return nearest, true
end

return M

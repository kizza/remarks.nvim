-- Remarks on disk, and the only code in the project that reads or writes them. The editor requires
-- this module directly; the CLI reaches the same functions through `nvim -l`, so the two sides agree
-- about the format by construction rather than by keeping two implementations in step.
--
-- One JSON file per source file, at the matching path under `.remarks/`, holding an array with one
-- remark per line — compact enough to write without a pretty-printer, laid out so the file still
-- reads when you cat it.
--
-- Remarks with no source file to sit under share `general.json`, which takes the place of a source file
-- called `general` at the root of the repository: that one name cannot be remarked on.
local M = {}

M.DIRECTORY = ".remarks"
M.GENERAL = "general"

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

-- Not `vim.fn.mkdir` with "p", which fails if another process creates any level of the path first.
function M.ensure_directory(path, mode)
  if vim.uv.fs_stat(path) then
    return
  end

  mode = mode or tonumber("755", 8)
  M.ensure_directory(vim.fs.dirname(path), mode)
  local created, problem, code = vim.uv.fs_mkdir(path, mode)
  if not created and code ~= "EEXIST" then
    error(problem, 0)
  end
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

-- What a commit said it did, which still identifies the commit once a rebase has replaced its hash.
function M.commit_subject(repository_root, revision)
  return git_output(repository_root, "log", "-1", "--format=%s", revision)
end

-- Nil when the revision is not a commit in this repository.
function M.commit_revision(repository_root, revision)
  return git_output(repository_root, "rev-parse", "--short", "--verify", "--quiet", revision .. "^{commit}")
end

function M.user_name(repository_root)
  return git_output(repository_root, "config", "--get", "user.name")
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

-- Nil for anything outside the repository, or whose name is reserved, which is how the editor decides a
-- buffer is not reviewable.
function M.relative_file(repository_root, absolute_path)
  local prefix = repository_root .. "/"
  if absolute_path:sub(1, #prefix) ~= prefix then
    return nil
  end

  local relative_file = absolute_path:sub(#prefix + 1)
  return relative_file ~= M.GENERAL and relative_file or nil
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
  return vim.tbl_filter(M.recognised, vim.tbl_map(M.upgraded, decoded))
end

-- A record written before `about` existed had its location at the top level and was always about
-- code. It gains no author: nobody recorded one, and `unknown` is a different answer from `agent`.
function M.upgraded(record)
  if type(record) ~= "table" or record.about ~= nil or record.file == nil then
    return record
  end

  return {
    id = record.id,
    created_at = record.created_at,
    comment = record.comment,
    about = {
      type = "code",
      repository = record.repository,
      branch = record.branch,
      commit = record.commit,
      file = record.file,
      line = record.line,
      end_line = record.end_line,
      snapshot = record.snapshot,
    },
  }
end

-- The fields every reader goes on to use without checking. An entry missing one is not an error: a
-- stale remark left on disk should cost nothing more than being ignored.
function M.recognised(remark)
  if type(remark) ~= "table" or type(remark.comment) ~= "string" or type(remark.about) ~= "table" then
    return false
  end

  local about = remark.about
  if about.type ~= "code" then
    return type(about.type) == "string"
  end
  return type(about.file) == "string" and type(about.line) == "number" and type(about.end_line) == "number"
end

-- Encoded field by field rather than handed to `vim.json.encode` whole, because a Lua table has no
-- order and this file is meant to be read: who and when first, then what was said, then about what.
local FIELD_ORDER = { "id", "author", "model", "created_at", "comment", "about", "resolution" }

local NESTED_FIELD_ORDER = {
  about = {
    "type",
    "repository",
    "number",
    "url",
    "branch",
    "commit",
    "file",
    "line",
    "end_line",
    "snapshot",
  },
  resolution = { "type", "message", "at" },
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

local function encode_fields(record, field_order)
  local fields = {}
  for _, name in ipairs(field_order) do
    local value = record[name]
    if value ~= nil then
      local nested = NESTED_FIELD_ORDER[name]
      local encoded = nested and encode_fields(value, nested) or vim.json.encode(sanitised(value))
      table.insert(fields, ('"%s":%s'):format(name, encoded))
    end
  end
  return "{" .. table.concat(fields, ",") .. "}"
end

-- Exported because the archive writes the same shape to a different file, and one encoder is what
-- keeps the two formats from drifting.
function M.encode(remark)
  return encode_fields(remark, FIELD_ORDER)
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

  M.ensure_directory(vim.fs.dirname(path))

  local lines = {}
  for _, remark in ipairs(remarks) do
    table.insert(lines, "  " .. M.encode(remark))
  end

  M.replace(path, "[\n" .. table.concat(lines, ",\n") .. "\n]\n")
end

-- Written beside the file and renamed over it, so a reader meets the old contents or the new, never
-- half of either.
function M.replace(path, contents)
  local temporary = ("%s.%d.tmp"):format(path, vim.uv.os_getpid())
  local descriptor = assert(io.open(temporary, "w"))
  assert(descriptor:write(contents))
  assert(descriptor:close())
  assert(vim.uv.fs_rename(temporary, path))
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

-- Remarks that are not about code come first, oldest to newest; the rest follow the source.
local function precedes(left, right)
  local left_file, right_file = left.about.file or "", right.about.file or ""
  if left_file ~= right_file then
    return left_file < right_file
  end
  if left.about.line ~= right.about.line then
    return left.about.line < right.about.line
  end
  return (left.created_at or "") < (right.created_at or "")
end

-- Every remark in the repository. There is only one state, so this is also the list of outstanding
-- remarks.
function M.all(repository_root)
  local remarks = {}
  for _, relative_file in ipairs(M.files(repository_root)) do
    vim.list_extend(remarks, M.read(repository_root, relative_file))
  end
  table.sort(remarks, precedes)
  return remarks
end

local function storage_file(about)
  return about.file or M.GENERAL
end

local function generate_identifier()
  return ("%06x"):format(math.random(0, 16 ^ 6 - 1))
end

function M.timestamp()
  return os.date("!%Y-%m-%dT%H:%M:%SZ")
end

local function generate_untaken_identifier(remarks)
  local taken = {}
  for _, remark in ipairs(remarks) do
    taken[remark.id] = true
  end

  local identifier = generate_identifier()
  while taken[identifier] do
    identifier = generate_identifier()
  end
  return identifier
end

function M.add(repository_root, attributes)
  math.randomseed(vim.uv.hrtime())

  local about = vim.deepcopy(attributes.about)
  if about.type == "code" then
    about.end_line = about.end_line or about.line
  end
  if about.type ~= "project" then
    about.branch = M.branch_name(repository_root)
    about.commit = about.commit or M.head_revision(repository_root)
  end

  local remark = {
    author = attributes.author,
    model = attributes.model,
    created_at = M.timestamp(),
    comment = attributes.comment,
    about = about,
  }

  return M.locked(repository_root, function()
    local relative_file = storage_file(about)
    local remarks = M.read(repository_root, relative_file)
    remark.id = generate_untaken_identifier(remarks)

    table.insert(remarks, remark)
    table.sort(remarks, precedes)
    M.write(repository_root, relative_file, remarks)
    return remark
  end)
end

-- A change takes milliseconds, so a lock this old was left by a process that died. The wait is the
-- longer of the two: a lock left behind is always outlasted.
local LOCK_STALE_SECONDS = 5
local LOCK_WAIT_SECONDS = 6
local LOCK_RETRY_MILLISECONDS = 20

function M.lock_path(repository_root)
  return repository_root .. "/" .. M.DIRECTORY .. "/.remarks.lock"
end

local function acquire_lock(path)
  M.ensure_directory(vim.fs.dirname(path))

  local deadline = vim.uv.hrtime() + LOCK_WAIT_SECONDS * 1e9
  while true do
    local created, problem, code = vim.uv.fs_mkdir(path, tonumber("700", 8))
    if created then
      return
    end
    if code ~= "EEXIST" then
      error("could not lock the remarks: " .. problem, 0)
    end
    if vim.uv.hrtime() > deadline then
      error("the remarks are being changed by another process: " .. path, 0)
    end

    local held = vim.uv.fs_stat(path)
    if held and os.time() - held.mtime.sec > LOCK_STALE_SECONDS then
      vim.uv.fs_rmdir(path)
    else
      vim.uv.sleep(LOCK_RETRY_MILLISECONDS)
    end
  end
end

-- Reading a file, changing it and writing it back is one step to every other session, so two adding
-- at once both keep their remark.
function M.locked(repository_root, change)
  local path = M.lock_path(repository_root)
  acquire_lock(path)

  local succeeded, result, problem = pcall(change)
  vim.uv.fs_rmdir(path)
  if not succeeded then
    error(result, 0)
  end
  return result, problem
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
  return M.locked(repository_root, function()
    local remark, problem = M.find(repository_root, identifier)
    if not remark then
      return nil, problem
    end

    local relative_file = storage_file(remark.about)
    local remaining = {}
    for _, candidate in ipairs(M.read(repository_root, relative_file)) do
      if candidate.id ~= remark.id then
        table.insert(remaining, candidate)
      end
    end
    M.write(repository_root, relative_file, remaining)

    return remark
  end)
end

-- Returns the remarks it removed rather than a count of them: the caller wants to know what it just
-- destroyed, and everything a count can answer the list answers too.
function M.clear(repository_root, relative_file)
  return M.locked(repository_root, function()
    local cleared = {}
    for _, file in ipairs(relative_file and { relative_file } or M.files(repository_root)) do
      vim.list_extend(cleared, M.read(repository_root, file))
      M.write(repository_root, file, {})
    end
    return cleared
  end)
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
  local recorded_line, snapshot = remark.about.line, remark.about.snapshot
  if not snapshot or #snapshot == 0 then
    return recorded_line, false
  end

  local nearest, nearest_distance = nil, math.huge
  for row = 1, #lines - #snapshot + 1 do
    if matches_at(lines, row, snapshot) then
      local distance = math.abs(row - recorded_line)
      if distance < nearest_distance then
        nearest, nearest_distance = row, distance
      end
    end
  end

  if not nearest then
    return recorded_line, false
  end
  return nearest, true
end

return M

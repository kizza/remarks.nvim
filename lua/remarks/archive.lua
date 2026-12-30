-- Every remark an agent removes, kept outside every repository. `.remarks/` is the review in
-- progress; this is the record of what the review said, and it outlives the branch, the worktree and
-- the repository itself.
--
-- Only the CLI archives. The CLI is the agent's interface, so a remark that leaves through it left
-- because it was addressed — worth keeping. A remark you delete in the editor you are taking back,
-- and taking something back should not leave a trace.
--
-- Append-only JSONL, one file per month, so "everything I said in September" is one `cat`.
local store = require("remarks.store")

local M = {}

local function data_home()
  local configured = os.getenv("XDG_DATA_HOME")
  if configured and configured ~= "" then
    return configured
  end
  return os.getenv("HOME") .. "/.local/share"
end

function M.directory()
  return data_home() .. "/remarks"
end

function M.path()
  return M.directory() .. "/" .. os.date("!%Y-%m") .. ".jsonl"
end

-- A record is one line or it is nothing. `vim.json.encode` throws on invalid UTF-8, which the source
-- a remark quotes may well contain, and a newline that survived encoding would corrupt every record
-- after it — so both are refused here rather than written and discovered by whoever reads the file a
-- year later.
local function line_for(record)
  local encoded_successfully, encoded = pcall(store.encode, record)
  if not encoded_successfully or type(encoded) ~= "string" or encoded:find("\n", 1, true) then
    return nil
  end
  return encoded
end

-- Written in one `O_APPEND` call, which is atomic at this size: two worktrees resolving at the same
-- moment interleave records rather than tearing one.
local function append(repository_root, remarks, resolution)
  local repository = store.repository_name(repository_root)

  local lines = {}
  for _, remark in ipairs(remarks) do
    local archived = vim.deepcopy(remark)
    archived.resolution = vim.tbl_extend("force", resolution, { at = store.timestamp() })
    if archived.about.type ~= "project" then
      archived.about.repository = repository
    end

    local line = line_for(archived)
    if line then
      table.insert(lines, line)
    end
  end
  if vim.tbl_isempty(lines) then
    return
  end

  store.ensure_directory(M.directory(), tonumber("700", 8))

  local descriptor = vim.uv.fs_open(M.path(), "a", tonumber("600", 8))
  if not descriptor then
    return
  end
  vim.uv.fs_write(descriptor, table.concat(lines, "\n") .. "\n")
  vim.uv.fs_close(descriptor)
end

-- Nothing here may fail the command that is removing the remark. A full disk, a read-only home, a
-- line that would not encode: the remark still goes, the record is just short one entry.
function M.record(repository_root, remarks, resolution)
  pcall(append, repository_root, remarks, resolution)
end

function M.all()
  local records = {}
  for _, path in ipairs(M.files(M.directory())) do
    for line in io.lines(path) do
      local decoded_successfully, decoded = pcall(vim.json.decode, line)
      local record = decoded_successfully and store.upgraded(decoded)
      if store.recognised(record) then
        table.insert(records, record)
      end
    end
  end
  return records
end

-- One file per month, oldest first. Anything else in the directory is somebody's notes.
function M.files(directory)
  local paths = {}
  for name in vim.fs.dir(directory) do
    if name:match("^%d%d%d%d%-%d%d%.jsonl$") then
      table.insert(paths, directory .. "/" .. name)
    end
  end
  table.sort(paths)
  return paths
end

return M

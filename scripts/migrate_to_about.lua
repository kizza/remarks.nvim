-- Rewrites remarks from before `about` existed into the shape `store.lua` writes now:
--
--   nvim --clean -l scripts/migrate_to_about.lua [--archive <directory>] [<directory>...]
--
-- Takes the archive's monthly files, from `${XDG_DATA_HOME:-~/.local/share}/remarks` unless told
-- otherwise, and every `.remarks/` folder at or under the directories given. Each original stays
-- beside its rewrite as `<file>.before-about`. A file with nothing to rewrite is left alone, so
-- running it twice changes nothing.
local source = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")
package.path = vim.fs.dirname(vim.fs.dirname(source)) .. "/lua/?.lua;" .. package.path

local archive = require("remarks.archive")
local store = require("remarks.store")

local SKIPPED_DIRECTORIES = { [".git"] = true, node_modules = true }

local function read(path)
  local descriptor = assert(io.open(path, "r"))
  local contents = descriptor:read("*a")
  descriptor:close()
  return contents
end

-- A second original, from a file the old tool wrote to after the first run, never replaces the first.
local function backup_path(path)
  local candidate, attempt = path .. ".before-about", 1
  while vim.uv.fs_stat(candidate) do
    attempt = attempt + 1
    candidate = ("%s.before-about-%d"):format(path, attempt)
  end
  return candidate
end

-- Nil for anything already in the new shape, or in no shape this knows, which is kept as it stands.
local function upgraded(record)
  local remark = store.upgraded(record)
  return remark ~= record and store.recognised(remark) and store.encode(remark) or nil
end

local function convert_archive(contents)
  local lines, rewritten = {}, 0
  for line in contents:gmatch("[^\n]+") do
    local decoded_successfully, record = pcall(vim.json.decode, line)
    local encoded = decoded_successfully and upgraded(record)
    rewritten = rewritten + (encoded and 1 or 0)
    table.insert(lines, encoded or line)
  end
  return table.concat(lines, "\n") .. "\n", rewritten
end

local function convert_outstanding(contents)
  local decoded_successfully, records = pcall(vim.json.decode, contents)
  if not decoded_successfully or type(records) ~= "table" then
    return contents, 0
  end

  local entries, rewritten = {}, 0
  for _, record in ipairs(records) do
    local encoded = upgraded(record)
    rewritten = rewritten + (encoded and 1 or 0)
    table.insert(entries, "  " .. (encoded or vim.json.encode(record)))
  end
  return "[\n" .. table.concat(entries, ",\n") .. "\n]\n", rewritten
end

-- Moved aside before it is read, then appended to, so a remark archived by another session while this
-- runs lands in one file or the other rather than being written over.
local function rewrite_archive(path)
  local _, pending = convert_archive(read(path))
  if pending == 0 then
    return 0
  end

  local mode = vim.uv.fs_stat(path).mode % tonumber("1000", 8)
  local original = backup_path(path)
  assert(vim.uv.fs_rename(path, original))

  local contents, rewritten = convert_archive(read(original))
  local descriptor = assert(vim.uv.fs_open(path, "a", mode))
  assert(vim.uv.fs_write(descriptor, contents))
  assert(vim.uv.fs_close(descriptor))
  return rewritten
end

-- These files are only ever written whole, so the rewrite takes the store's lock and replaces the file.
local function rewrite_outstanding(folder, path)
  local _, pending = convert_outstanding(read(path))
  if pending == 0 then
    return 0
  end

  return store.locked(vim.fs.dirname(folder), function()
    local contents, rewritten = convert_outstanding(read(path))
    assert(vim.uv.fs_copyfile(path, backup_path(path), { excl = true }))
    store.replace(path, contents)
    return rewritten
  end)
end

local function remarks_folders(directory, found)
  if vim.fs.basename(directory) == store.DIRECTORY then
    table.insert(found, directory)
    return found
  end

  for name, kind in vim.fs.dir(directory) do
    if kind == "directory" and not SKIPPED_DIRECTORIES[name] then
      remarks_folders(directory .. "/" .. name, found)
    end
  end
  return found
end

local function report(path, rewritten)
  if rewritten > 0 then
    io.stdout:write(("%4d  %s\n"):format(rewritten, path))
  end
end

local archive_directory, directories = archive.directory(), {}
local arguments = _G.arg or {}
local index = 1
while index <= #arguments do
  if arguments[index] == "--archive" then
    index = index + 1
    archive_directory = assert(arguments[index], "--archive needs a directory")
  else
    table.insert(directories, vim.fs.normalize(vim.fn.fnamemodify(arguments[index], ":p")))
  end
  index = index + 1
end

for _, path in ipairs(archive.files(archive_directory)) do
  report(path, rewrite_archive(path))
end

for _, directory in ipairs(directories) do
  assert(vim.uv.fs_stat(directory), "no such directory: " .. directory)
  for _, folder in ipairs(remarks_folders(directory, {})) do
    for name, kind in vim.fs.dir(folder, { depth = 32 }) do
      if kind == "file" and name:sub(-5) == ".json" then
        local path = folder .. "/" .. name
        report(path, rewrite_outstanding(folder, path))
      end
    end
  end
end

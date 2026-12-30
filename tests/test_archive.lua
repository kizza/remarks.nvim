local archive = require("remarks.archive")
local store = require("remarks.store")

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local T = new_set()

local repository, data_home

local function archived_lines()
  return vim.fn.readfile(archive.path())
end

T["archiving what an agent removed"] = new_set({
  hooks = {
    pre_case = function()
      repository = vim.fn.tempname()
      vim.fn.mkdir(repository, "p")

      data_home = vim.fn.tempname()
      vim.uv.os_setenv("XDG_DATA_HOME", data_home)
    end,
  },
})

T["archiving what an agent removed"]["writes one line per remark, under the project's name"] = function()
  local remark = store.add(repository, { comment = "Why bypass normalization?",
    about = { type = "code", file = "src/invoice.ts", line = 84, snapshot = { "  const result = calculate(raw)" } } })

  archive.record(repository, { remark }, { type = "changed" })

  local lines = archived_lines()
  eq(#lines, 1)
  eq(vim.json.decode(lines[1]).about.repository, vim.fs.basename(repository))
  eq(vim.json.decode(lines[1]).comment, "Why bypass normalization?")
  eq(vim.json.decode(lines[1]).about.snapshot, { "  const result = calculate(raw)" })
end

T["archiving what an agent removed"]["keeps a multi-line comment on a single line"] = function()
  local remark = store.add(repository, { comment = "Two things here.\n\nThe second is the service object.",
    about = { type = "code", file = "src/invoice.ts", line = 84 } })

  archive.record(repository, { remark }, { type = "changed" })

  eq(#archived_lines(), 1)
  eq(vim.json.decode(archived_lines()[1]).comment, "Two things here.\n\nThe second is the service object.")
end

T["archiving what an agent removed"]["appends to the month already on disk"] = function()
  local first = store.add(repository, { comment = "First",
    about = { type = "code", file = "src/invoice.ts", line = 10 } })
  local second = store.add(repository, { comment = "Second",
    about = { type = "code", file = "src/invoice.ts", line = 20 } })

  archive.record(repository, { first }, { type = "changed" })
  archive.record(repository, { second }, { type = "changed" })

  eq(vim.tbl_map(function(line) return vim.json.decode(line).comment end, archived_lines()), { "First", "Second" })
end

-- A latin-1 source line would otherwise be written as a raw byte inside a JSON string: a file
-- Neovim reads back happily and every other reader refuses.
T["archiving what an agent removed"]["repairs source that is not UTF-8"] = function()
  local remark = store.add(repository, { comment = "Encoding?",
    about = { type = "code", file = "src/legacy.ts", line = 1, snapshot = { "const caf\xE9 = 1" } } })

  archive.record(repository, { remark }, { type = "changed" })

  local line = archived_lines()[1]
  eq(line:find("\xE9"), nil)
  eq(vim.json.decode(line).about.snapshot, { "const caf\239\191\189 = 1" })
end

T["archiving what an agent removed"]["is silent when there is nothing to record"] = function()
  archive.record(repository, {}, { type = "changed" })

  eq(vim.uv.fs_stat(archive.path()), nil)
end

return T

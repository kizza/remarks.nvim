local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local T = new_set()

local SCRIPT = vim.fn.getcwd() .. "/scripts/migrate_to_about.lua"

T["migrating to `about`"] = new_set()

T["migrating to `about`"]["rewrites the archive and outstanding remarks once, keeping the originals"] = function()
  local archive, worktrees = vim.fn.tempname(), vim.fn.tempname()
  local archived, outstanding = archive .. "/2026-09.jsonl", worktrees .. "/billing/.remarks/bill.ts.json"
  vim.fn.mkdir(archive, "p")
  vim.fn.mkdir(vim.fs.dirname(outstanding), "p")
  vim.fn.writefile({
    '{"id":"aaaaaa","repository":"invoicing","file":"bill.ts","line":1,"end_line":2,"commit":"7c386a3",'
      .. '"created_at":"2026-09-22T12:00:00Z","comment":"Old","snapshot":["a","b"]}',
    '{"id":"bbbbbb","author":"agent","created_at":"2026-09-23T12:00:00Z","comment":"New",'
      .. '"about":{"type":"project","url":"https://example.com"}}',
  }, archived)
  vim.fn.writefile({ '[{"id":"cccccc","file":"bill.ts","line":3,"end_line":3,"comment":"Standing"}]' }, outstanding)
  local original = vim.fn.readfile(archived)

  local command = { vim.v.progpath, "--clean", "-l", SCRIPT, "--archive", archive, worktrees }
  vim.system(command):wait()
  local second_run = vim.system(command, { text = true }):wait()

  eq(vim.fn.readfile(archived), {
    '{"id":"aaaaaa","created_at":"2026-09-22T12:00:00Z","comment":"Old",'
      .. '"about":{"type":"code","repository":"invoicing","commit":"7c386a3","file":"bill.ts","line":1,"end_line":2,"snapshot":["a","b"]}}',
    original[2],
  })
  eq(vim.fn.readfile(outstanding), {
    "[",
    '  {"id":"cccccc","comment":"Standing","about":{"type":"code","file":"bill.ts","line":3,"end_line":3}}',
    "]",
  })
  eq(vim.fn.readfile(archived .. ".before-about"), original)
  eq({ second_run.code, second_run.stdout }, { 0, "" })
end

return T

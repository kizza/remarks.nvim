local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local T = new_set()

local MAIN = vim.fn.getcwd() .. "/lua/remarks/main.lua"

local directory, data_home

local function git(...)
  local identified = { "git", "-c", "user.email=test@example.com", "-c", "user.name=Test", ... }
  vim.system(identified, { cwd = directory }):wait()
end

local function remarks(...)
  local command = { vim.v.progpath, "--clean", "-l", MAIN, ... }
  return vim.system(command, { cwd = directory, env = { XDG_DATA_HOME = data_home }, text = true }):wait()
end

local function decoded(...)
  return vim.json.decode(remarks(...).stdout)
end

local function in_an_empty_directory()
  directory, data_home = vim.fn.tempname(), vim.fn.tempname()
  vim.fn.mkdir(directory, "p")
end

local function in_a_repository()
  in_an_empty_directory()
  git("init", "--initial-branch", "billing", ".")
  vim.fn.writefile({ "export function bill() {", "  return calculate(raw)", "}" }, directory .. "/invoice.ts")
  git("add", ".")
  git("commit", "--message", "Calculate the invoice")
end

T["adding a remark"] = new_set({ hooks = { pre_case = in_a_repository } })

T["adding a remark"]["on code quotes the source, from `agent` and no model unless told"] = function()
  remarks("add", "invoice.ts:2", "Why bypass normalization?")

  local remark = decoded("list", "--json")[1]
  eq({ remark.author, remark.model, remark.comment }, { "agent", nil, "Why bypass normalization?" })
  eq({ remark.about.type, remark.about.line, remark.about.branch }, { "code", 2, "billing" })
  eq(remark.about.snapshot, { "  return calculate(raw)" })
end

T["adding a remark"]["on a commit takes HEAD, and its subject as the snapshot"] = function()
  remarks("add", "--about", "commit", "--author", "robin", "--model", "human", "Two ideas in one commit")

  local remark = decoded("list", "--json")[1]
  eq({ remark.author, remark.model, remark.about.type }, { "robin", "human", "commit" })
  eq(remark.about.snapshot, { "Calculate the invoice" })
end

T["adding a remark"]["on a pull request records its number and what prompted it"] = function()
  remarks("add", "--about", "pr", "--number", "12", "--snapshot", "Led with the mechanism", "Lead with the goal")

  local about = decoded("list", "--json")[1].about
  eq({ about.type, about.number, about.snapshot }, { "pull request", 12, { "Led with the mechanism" } })
end

T["adding a remark"]["on a pull request records where the work stood"] = function()
  remarks("add", "--about", "pr", "--number", "12", "Lead with the goal")

  local about = decoded("list", "--json")[1].about
  local head = vim.system({ "git", "rev-parse", "--short", "HEAD" }, { cwd = directory, text = true }):wait().stdout
  eq({ about.branch, about.commit }, { "billing", vim.trim(head) })
end

T["adding a remark"]["on a pull request needs its number"] = function()
  local result = remarks("add", "--about", "pr", "Lead with the goal")

  eq({ result.code, result.stderr:match("^%-%-about pr needs %-%-number") ~= nil }, { 1, true })
end

T["adding a remark"]["refuses the one file whose name is reserved"] = function()
  vim.fn.writefile({ "notes" }, directory .. "/general")

  eq(remarks("add", "general:1", "Why is this here?").code, 1)
end

T["adding a remark"]["refuses a credential without printing it"] = function()
  local result = remarks("add", "invoice.ts:2", "Use password=hunter2 here")

  eq({ result.code, result.stdout }, { 1, "" })
  eq(result.stderr:find("password or secret", 1, true) ~= nil, true)
  eq(result.stderr:find("hunter2", 1, true), nil)
end

T["adding a remark"]["refuses a credential in the source it would quote"] = function()
  vim.fn.writefile({ 'const api_key = "a1b2c3d4e5"' }, directory .. "/client.ts")

  remarks("add", "client.ts:1", "Read this from the environment")

  eq(decoded("list", "--json"), {})
end

T["adding a remark"]["refuses an option it does not know, rather than recording it"] = function()
  local result = remarks("add", "invoice.ts:2", "--autor", "robin", "Why bypass normalization?")

  eq({ result.code, result.stderr }, { 1, "unknown option --autor\n" })
end

T["outside a repository"] = new_set({ hooks = { pre_case = in_an_empty_directory } })

T["outside a repository"]["a remark on a project can be added, listed and resolved"] = function()
  remarks("add", "--about", "project", "--url", "https://example.com/projects/1", "Release on Fridays")

  local remark = decoded("list", "--json")[1]
  remarks("resolve", remark.id, "--with", "answered")

  eq(remark.about, { type = "project", url = "https://example.com/projects/1" })
  eq(remarks("list").code, 1)
  eq(decoded("archived", "--json")[1].about, { type = "project", url = "https://example.com/projects/1" })
end

T["outside a repository"]["listing nothing is an error, and creates nothing"] = function()
  local result = remarks("list", "--json")

  eq({ result.code, result.stdout, result.stderr }, { 1, "", "not inside a git repository\n" })
  eq(vim.uv.fs_stat(data_home), nil)
end

T["outside a repository"]["resolving needs the whole id"] = function()
  remarks("add", "--about", "project", "--url", "https://example.com/projects/1", "Release on Fridays")
  local id = decoded("list", "--json")[1].id

  local result = remarks("resolve", id:sub(1, 3), "--with", "stale")

  eq({ result.code, result.stderr }, { 1, "not inside a git repository\n" })
  eq(#decoded("list", "--json"), 1)
end

T["listing remarks"] = new_set({ hooks = { pre_case = in_a_repository } })

T["listing remarks"]["shows who each is from, and drift only for code"] = function()
  remarks("add", "invoice.ts:2", "--author", "reviewer", "Why bypass normalization?")
  remarks("add", "--about", "pr", "--number", "12", "--author", "robin", "Lead with the goal")
  vim.fn.writefile({ "// Billing", "export function bill() {", "  return calculate(raw)" }, directory .. "/invoice.ts")

  local listed = remarks("list").stdout:gsub("%x%x%x%x%x%x  ", "")

  eq(listed, table.concat({
    "robin  pull request 12",
    "    Lead with the goal",
    "reviewer  invoice.ts:2  (now line 3)",
    "    Why bypass normalization?",
    "",
  }, "\n"))
end

T["resolving a remark"] = new_set({ hooks = { pre_case = in_a_repository } })

T["resolving a remark"]["archives it with how it was resolved"] = function()
  remarks("add", "invoice.ts:2", "Why bypass normalization?")
  local id = decoded("list", "--json")[1].id

  remarks("resolve", id, "--with", "changed", "Normalizes first")

  local resolution = decoded("archived", "--json")[1].resolution
  eq({ resolution.type, resolution.message }, { "changed", "Normalizes first" })
  eq(resolution.at:match("^%d+%-%d+%-%d+T") ~= nil, true)
  eq(decoded("list", "--json"), {})
end

T["resolving a remark"]["needs a type, and a reason to decline"] = function()
  remarks("add", "invoice.ts:2", "Why bypass normalization?")
  local id = decoded("list", "--json")[1].id

  eq(remarks("resolve", id).code, 1)
  eq(remarks("resolve", id, "--with", "ignored").code, 1)
  eq(remarks("resolve", id, "--with", "declined").code, 1)
  eq(#decoded("list", "--json"), 1)
end

T["resolving a remark"]["clearing applies one resolution to everything it removes"] = function()
  remarks("add", "invoice.ts:2", "Why bypass normalization?")
  remarks("add", "--about", "commit", "Two ideas in one commit")

  remarks("clear", "--with", "stale", "The branch was dropped")

  local archived = decoded("archived", "--json")
  eq({ archived[1].resolution.type, archived[2].resolution.type }, { "stale", "stale" })
end

T["reading the archive"] = new_set({
  hooks = {
    pre_case = function()
      in_an_empty_directory()
      vim.fn.mkdir(data_home .. "/remarks", "p")
      vim.fn.writefile({ -- from before `about`
        '{"id":"aaaaaa","repository":"invoicing","file":"bill.ts","line":1,"end_line":1,'
          .. '"created_at":"2026-09-22T12:00:00Z","comment":"Old"}',
      }, data_home .. "/remarks/2026-09.jsonl")
      vim.fn.writefile({
        '{"id":"bbbbbb","author":"reviewer","created_at":"2026-09-30T12:00:00Z","comment":"Late",'
          .. '"about":{"type":"code","repository":"invoicing","file":"bill.ts","line":2,"end_line":2},'
          .. '"resolution":{"type":"changed","at":"2026-10-02T12:00:00Z"}}',
        '{"id":"cccccc","author":"robin","created_at":"2026-10-03T12:00:00Z","comment":"Goal",'
          .. '"about":{"type":"pull request","repository":"shipping","number":12},'
          .. '"resolution":{"type":"answered","at":"2026-10-03T13:00:00Z"}}',
      }, data_home .. "/remarks/2026-10.jsonl")
    end,
  },
  parametrize = {
    { { "aaaaaa", "bbbbbb", "cccccc" } },
    { { "bbbbbb" }, "--author", "reviewer" },
    { { "aaaaaa" }, "--author", "unknown" },
    { { "bbbbbb", "cccccc" }, "--since", "2026-10-01" }, -- one was written before then and resolved after
    { { "aaaaaa", "bbbbbb" }, "--repository", "invoicing" },
    { { "cccccc" }, "--number", "12" },
  },
})

T["reading the archive"]["selects across every month"] = function(expected, ...)
  local selected = decoded("archived", "--json", ...)

  eq(vim.tbl_map(function(record) return record.id end, selected), expected)
end

return T

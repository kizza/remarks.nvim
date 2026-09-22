local store = require("remarks.store")

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local T = new_set()

T["relocating a remark against changed source"] = new_set()

T["relocating a remark against changed source"]["follows its snapshot when the file shifts"] = function()
  local remark = { line = 3, end_line = 3, snapshot = { "    const result = calculateInvoice(raw)" } }
  local lines = { "import { normalize }", "", "export function bill() {", "  if (delivered) {",
    "    const result = calculateInvoice(raw)", "  }", "}" }

  local line, located = store.locate(remark, lines)

  eq({ line, located }, { 5, true })
end

T["relocating a remark against changed source"]["reports the recorded line as a hint once its snapshot is gone"] = function()
  local remark = { line = 3, end_line = 3, snapshot = { "    const result = calculateInvoice(raw)" } }
  local lines = { "export function bill() {", "  return normalizeInvoice(raw)", "}" }

  local line, located = store.locate(remark, lines)

  eq({ line, located }, { 3, false })
end

T["relocating a remark against changed source"]["takes the match nearest the recorded line"] = function()
  local remark = { line = 6, end_line = 6, snapshot = { "  return result" } } -- `return result` appears three times
  local lines = { "function a() {", "  return result", "}", "function b() {", "  return result", "}",
    "function c() {", "  return result", "}" }

  local line, located = store.locate(remark, lines)

  eq({ line, located }, { 5, true })
end

T["relocating a remark against changed source"]["matches every line of a range, not just the first"] = function()
  local remark = { line = 1, end_line = 2, snapshot = { "if (delivered) {", "  charge()" } }
  local lines = { "if (delivered) {", "  refund()", "}", "if (delivered) {", "  charge()", "}" }

  local line, located = store.locate(remark, lines)

  eq({ line, located }, { 4, true })
end

local repository

T["persisting remarks"] = new_set({
  hooks = {
    pre_case = function()
      repository = vim.fn.tempname()
      vim.fn.mkdir(repository, "p")
    end,
  },
})

T["persisting remarks"]["reads back what was written"] = function()
  store.add(repository, { file = "src/invoice.ts", line = 84, end_line = 84,
    comment = "Why bypass normalization?", snapshot = { "const result = calculate(raw)" } })

  local remarks = store.read(repository, "src/invoice.ts")

  eq({ remarks[1].line, remarks[1].comment }, { 84, "Why bypass normalization?" })
end

T["persisting remarks"]["ignores an entry the format no longer recognises"] = function()
  vim.fn.mkdir(repository .. "/.remarks/src", "p")
  vim.fn.writefile({
    '[{"id":"3b95ba","file":"src/invoice.ts","line":7,"end_line":7,"text":"Written by an older release"},',
    ' {"id":"acf668","file":"src/invoice.ts","line":84,"end_line":84,"comment":"Why bypass normalization?"}]',
  }, store.storage_path(repository, "src/invoice.ts"))

  local remarks = store.read(repository, "src/invoice.ts")

  eq(vim.tbl_map(function(remark) return remark.id end, remarks), { "acf668" })
end

T["persisting remarks"]["resolving one leaves the others standing"] = function()
  local kept = store.add(repository, { file = "src/invoice.ts", line = 10, comment = "First" })
  local resolved = store.add(repository, { file = "src/invoice.ts", line = 20, comment = "Second" })

  store.resolve(repository, resolved.id)

  eq(vim.tbl_map(function(remark) return remark.id end, store.all(repository)), { kept.id })
end

T["persisting remarks"]["refuses a prefix that matches more than one remark"] = function()
  store.add(repository, { file = "src/invoice.ts", line = 10, comment = "First" })
  store.add(repository, { file = "src/invoice.ts", line = 20, comment = "Second" })

  local remark, problem = store.find(repository, "")

  eq({ remark, problem }, { nil, "`` matches 2 remarks" })
end

T["persisting remarks"]["removes the file once its last remark goes"] = function()
  local only = store.add(repository, { file = "src/invoice.ts", line = 10, comment = "First" })

  store.resolve(repository, only.id)

  eq(vim.uv.fs_stat(store.storage_path(repository, "src/invoice.ts")), nil)
end

T["recording where the work stood"] = new_set()

T["recording where the work stood"]["names the branch a rebase detached from"] = function()
  local worktree = vim.fn.tempname()
  vim.fn.mkdir(worktree .. "/.git/rebase-merge", "p")
  local function git(...)
    local identified = { "git", "-c", "user.email=test@example.com", "-c", "user.name=Test", ... }
    vim.system(identified, { cwd = worktree }):wait()
  end
  git("init", "--initial-branch", "billing", ".")
  git("commit", "--allow-empty", "-m", "Extract the normalization helper")
  git("checkout", "--detach") -- where `rebase -i` leaves HEAD at every stop
  vim.fn.writefile({ "refs/heads/billing" }, worktree .. "/.git/rebase-merge/head-name")

  local remark = store.add(worktree, { file = "src/invoice.ts", line = 84, comment = "Why bypass normalization?" })

  eq(remark.branch, "billing")
end

return T

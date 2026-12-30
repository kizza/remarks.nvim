local author = require("remarks.author")
local config = require("remarks.config")
local remarks = require("remarks")
local store = require("remarks.store")

local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local T = new_set()

local repository, open_box

T["writing in the editor"] = new_set({
  hooks = {
    pre_case = function()
      repository = vim.uv.fs_realpath(vim.fs.dirname(vim.fn.tempname())) .. "/" .. vim.fs.basename(vim.fn.tempname())
      vim.fn.mkdir(repository, "p")
      vim.system({ "git", "init", "." }, { cwd = repository }):wait()
      vim.system({ "git", "config", "user.name", "Robin Example" }, { cwd = repository }):wait()
      vim.fn.writefile({ "export function bill() {", "  return calculate(raw)", "}" }, repository .. "/invoice.ts")

      open_box = author.open
    end,
    post_case = function()
      author.open = open_box
      config.setup()
      vim.cmd("silent! %bwipeout!")
    end,
  },
})

T["writing in the editor"]["records a human, by the first word of git's user name"] = function()
  author.open = function(_, on_accept) on_accept("Why bypass normalization?") end
  vim.cmd.edit(repository .. "/invoice.ts")

  remarks.add(2, 2)

  local remark = store.read(repository, "invoice.ts")[1]
  eq({ remark.author, remark.model, remark.comment }, { "robin", "human", "Why bypass normalization?" })
  eq({ remark.about.type, remark.about.line, remark.about.snapshot }, { "code", 2, { "  return calculate(raw)" } })
end

T["writing in the editor"]["reopens the box with the text when the remark cannot be saved"] = function()
  vim.fn.writefile({ "" }, repository .. "/.remarks") -- a file where the directory should go
  vim.cmd("noautocmd edit " .. repository .. "/invoice.ts")
  local opened_with = {}
  author.open = function(_, on_accept, text)
    table.insert(opened_with, text or "")
    if #opened_with == 1 then on_accept("Why bypass normalization?") end
  end
  local notify, notified = vim.notify, nil
  vim.notify = function(_, level) notified = level end

  remarks.add(2, 2)
  vim.notify = notify

  eq(opened_with, { "", "Why bypass normalization?" })
  eq(notified, vim.log.levels.ERROR)
end

T["writing in the editor"]["takes the configured author over git's"] = function()
  config.setup({ author = "sam" })

  eq(config.author(repository), "sam")
end

T["writing in the editor"]["lists only the remarks on code"] = function()
  store.add(repository, { comment = "On code", about = { type = "code", file = "invoice.ts", line = 2 } })
  store.add(repository, { comment = "On a pull request", about = { type = "pull request", number = 12 } })
  vim.cmd.edit(repository .. "/invoice.ts")

  remarks.quickfix()

  eq(vim.tbl_map(function(item) return item.text end, vim.fn.getqflist()), { "On code" })
end

T["writing in the editor"]["clears only the remarks on code"] = function()
  store.add(repository, { comment = "On code", about = { type = "code", file = "invoice.ts", line = 2 } })
  store.add(repository, { comment = "On a pull request", about = { type = "pull request", number = 12 } })
  vim.cmd.edit(repository .. "/invoice.ts")
  local confirm = vim.fn.confirm
  vim.fn.confirm = function() return 1 end -- Delete

  remarks.clear()
  vim.fn.confirm = confirm

  eq(vim.tbl_map(function(remark) return remark.comment end, store.all(repository)), { "On a pull request" })
end

return T

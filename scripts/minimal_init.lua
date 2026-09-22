vim.cmd("set rtp+=.")
vim.cmd("set rtp+=deps/mini.nvim")
require("mini.test").setup()

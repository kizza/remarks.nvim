-- Entry point for `nvim -l`, which hands the script its arguments in `_G.arg`. Run under `--clean`,
-- so the plugin puts itself on the module path rather than relying on a runtimepath it hasn't got.
local source = vim.fs.normalize(debug.getinfo(1, "S").source:sub(2))
local root = (source:gsub("/lua/remarks/main%.lua$", ""))

package.path = ("%s/lua/?.lua;%s/lua/?/init.lua;%s"):format(root, root, package.path)

require("remarks.cli").main(_G.arg or {})

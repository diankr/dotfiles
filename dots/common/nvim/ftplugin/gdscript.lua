local sidebar = require("ft_impl.gdscript.outline_sidebar")
sidebar.setup_keymaps(0)

if vim.g.gdscript_first_read == nil then
	vim.g.gdscript_first_read = true
end

-- Focus iterm app
local cmd = [[osascript -e 'tell application "iTerm2" to activate']]
vim.fn.jobstart(cmd, {detach = true})

-- Auto Open Snacks.Explorer + CocOutline when first_read
if vim.g.gdscript_first_read then
	sidebar.open_sidebar(function()
		vim.defer_fn(function()
			vim.cmd("wincmd l")
		end, 50)
	end)
	vim.g.gdscript_first_read = false
end

-- Markdown Snippets
require("snippets.gdscript")

-- run current godot scene & gdscript utils
require("ft_impl.gdscript.debugger")
require("ft_impl.gdscript.debug_run")
require("ft_impl.gdscript.locate_file")

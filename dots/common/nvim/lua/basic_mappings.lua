-- ==================== Basic Mappings ====================

local map = vim.keymap.set
local ns  = { noremap = true, silent = true }
local rs  = { remap   = true, silent = true }

-- Leader key
vim.g.mapleader = " "
vim.g.maplocalleader = vim.api.nvim_replace_termcodes("<BS>", true, true, true)
-- vim.g.maplocalleader = "-"

-- LazyNvim
map("n", "<leader>lz", ":Lazy<CR>", ns)

-- Save and quit
map("n", "Q", ":q<CR>", ns)
map("n", "<leader>qq", ":q<CR>", ns)
map("n", "<leader>fq", ":q!<CR>", ns)
map("n", "<leader>W", ":wq<CR>", ns)
map("n", "<leader>w" , ":w<CR>", ns)

-- Quick edit nvim config
map("n", "<leader>rc", ":e " .. vim.fn.expand("$HOME/.config/nvim/init.lua") .. "<CR>", ns)
map("n", "<leader>rv", ":e .nvimrc<CR>", ns)

-- Reload custom Lua config (without restarting Nvim)
local function reload_config()
	local core_modules = {
		"basic_mappings",
		"snippets.common",
		"editor.options",
		"editor.filetype",
		"editor.cursor",
		"editor.tab",
		"editor.window",
		"themes.terminal_colors",
	}
	for _, mod in ipairs(core_modules) do
		package.loaded[mod] = nil
		require(mod)
	end

	-- Also clear any dynamically loaded ft_impl modules
	for name, _ in pairs(package.loaded) do
		if name:match("^ft_impl%.") then
			package.loaded[name] = nil
		end
	end

	vim.notify("Nvim 核心 Lua 配置已重新加载！(插件配置变更请使用 :Lazy reload <插件名>)", vim.log.levels.INFO)
end

vim.api.nvim_create_user_command("ReloadConfig", reload_config, { desc = "Reload Nvim core Lua config" })
map("n", "<leader>rr", reload_config, vim.tbl_extend("force", ns, { desc = "Reload Core Lua Config" }))

-- source .nvimrc on save
do
  local grp = vim.api.nvim_create_augroup("NVIMRC", { clear = true })
  vim.api.nvim_create_autocmd("BufWritePost", {
    group = grp, pattern = "*.nvimrc",
    callback = function() vim.cmd("source %") end,
  })
end

-- redo
map("n", "<S-u>", "<C-r>", ns)

-- System clipboard
map("n", "<leader>Y", '"+yy', ns)
map("v", "Y", '"+y', { noremap = true })

-- Last Buffer
map("n", "<leader>#", ":b#<CR>", ns)

-- Better indenting
map("n", ",.", "%", { noremap = true })
map("v", "ki", "$%", { noremap = true })

-- Clear search highlight
map("n", "<leader><CR>", ":nohlsearch<CR>", ns)

-- Search for the word under the cursor and highlight all occurrences
map("n", "<leader>sdw", [[/\(\<\w\+\>\)\_s*\1]], { noremap = true })

-- Switch spaces and tabs
map("n", "<leader>tt", [[:%s/    /\t/g<CR>]], { noremap = true })
map("x", "<leader>tt", [[:s/    /\t/g<CR>]],  { noremap = true })

-- Fold toggle
map("n", "<leader>z", "za", ns)

-- Insert a new line below and back to normal mode
map("n", "<leader>o", "o<Esc>", ns)
map("n", "<leader>O", "O<Esc>", ns)

-- Insert: Insert {} at the end of the line and switch to the previous line to continue editing (preserve original macro sequence)
map("i", "<C-b>", "<ESC>A {}<ESC>i<CR><ESC>ko", { noremap = true })

-- Insert: Quickly start a new line in insert mode
map("i", "<C-CR>", "<Esc>o", { noremap = true })

-- Insert: Quickly move cursor to last
map("i", "<C-a>", "<Esc>A", { noremap = true })

-- black hole register for delete and change
map("n", "<leader>dd", [["_dd]], ns)
map("n", "<leader>cc", [["_cc]], ns)

-- Cursor Movement
map("n", "<S-k>", "7gk", ns)
map("n", "<S-j>", "7gj", ns)
map("n", "<leader>J", "J", ns)

-- Move current line
map("n", "<A-i>", ":m .-2<CR>==", ns)  -- Up
map("n", "<A-k>", ":m .+1<CR>==", ns)  -- Down

-- Comment
map("n", "co", "gcc", rs)
map("v", "co", "gc", rs)

-- Set Caps Case
map("n", "<leader>sc", "wb~", ns)
map("n", "<leader>sal", "guiw", ns)
map("n", "<leader>sau", "gUiw", ns)

-- Jump to Mark{char}
map("n", "gm", function()
	local ch = vim.fn.getcharstr()
	if ch and ch ~= "" then vim.cmd("normal! `" .. ch) end
end, ns)

-- Recording
local function toggle_record()
	local rec = vim.fn.reg_recording()
	if rec ~= "" then vim.cmd("normal! q") return end
	local reg = vim.fn.getcharstr()
	if reg ~= "" then vim.cmd("normal! q" .. reg) end
end
map("n", "R", toggle_record, ns)

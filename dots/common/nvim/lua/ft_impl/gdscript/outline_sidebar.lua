local M = {
	last_code_win = nil,
}

-- 获取指定路径或当前代码文件所在的目录 (当前 dir)
function M.get_file_dir(path)
	if not path or path == "" then
		local code_win = M.find_code_win()
		local buf = vim.api.nvim_win_get_buf(code_win)
		path = vim.api.nvim_buf_get_name(buf)
	end
	if not path or path == "" then
		return vim.fn.getcwd()
	end
	path = vim.fs.normalize(path)
	if vim.fn.isdirectory(path) == 1 then
		return path
	end
	return vim.fs.dirname(path)
end

-- 比例 6:4，且 outline 至少显示 8 行
local function calc_outline_height(total_h)
	local h = math.floor(total_h * 0.4)
	if h < 8 then
		h = 8
	end
	if total_h - h < 4 then
		h = math.max(1, total_h - 4)
	end
	return h
end

function M.get_outline_win()
	local ok, winid = pcall(vim.fn["coc#window#find"], "cocViewId", "OUTLINE")
	if ok and type(winid) == "number" and winid ~= -1 and vim.api.nvim_win_is_valid(winid) then
		return winid
	end
	return nil
end

function M.get_explorer()
	local ok, snacks = pcall(require, "snacks")
	if not ok then return nil end
	local explorer = snacks.picker.get({ source = "explorer" })[1]
	if explorer and not explorer.closed and explorer.layout and explorer.layout.root and vim.api.nvim_win_is_valid(explorer.layout.root.win) then
		return explorer
	end
	return nil
end

function M.find_code_win()
	local cur = vim.api.nvim_get_current_win()
	local cur_buf = vim.api.nvim_win_get_buf(cur)
	if vim.bo[cur_buf].buftype == "" and (vim.bo[cur_buf].ft == "gdscript" or vim.bo[cur_buf].ft == "gd") then
		return cur
	end
	for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		local b = vim.api.nvim_win_get_buf(w)
		if vim.bo[b].buftype == "" and (vim.bo[b].ft == "gdscript" or vim.bo[b].ft == "gd") then
			return w
		end
	end
	for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		local b = vim.api.nvim_win_get_buf(w)
		if vim.bo[b].buftype == "" then
			return w
		end
	end
	return cur
end

function M.jump_to_code()
	if M.last_code_win and vim.api.nvim_win_is_valid(M.last_code_win) then
		vim.api.nvim_set_current_win(M.last_code_win)
	else
		vim.cmd("wincmd l")
	end
end

function M.reveal_file(explorer, file)
	if not explorer or explorer.closed then
		return
	end
	if not file or file == "" or vim.fn.filereadable(file) ~= 1 then
		return
	end
	file = vim.fs.normalize(file)
	local target_dir = vim.fs.dirname(file)
	local Tree = require("snacks.explorer.tree")
	local Actions = require("snacks.explorer.actions")

	-- 如果目标文件不在当前 explorer 的 cwd 树内，则将 cwd 切换到目标文件所在目录
	if explorer:cwd() ~= target_dir and not Tree:in_cwd(explorer:cwd(), file) then
		explorer:set_cwd(target_dir)
	end
	Tree:open(file)
	Actions.update(explorer, { target = file, refresh = true })
end

function M.close_sidebar()
	local explorer = M.get_explorer()
	if explorer then
		explorer:close()
	end
	local outline_win = M.get_outline_win()
	if outline_win then
		pcall(vim.api.nvim_win_close, outline_win, true)
	end
end

function M.open_sidebar(on_ready)
	local code_win = M.find_code_win()
	M.last_code_win = code_win
	local code_buf = vim.api.nvim_win_get_buf(code_win)
	local code_file = vim.api.nvim_buf_get_name(code_buf)
	local target_dir = M.get_file_dir(code_file)

	local explorer = M.get_explorer()
	local outline_win = M.get_outline_win()

	if explorer and outline_win then
		if code_file ~= "" then
			M.reveal_file(explorer, code_file)
		end
		if on_ready then on_ready(outline_win) end
		return
	end

	local function setup_outline(box_win)
		local cur_outline = M.get_outline_win()
		if not cur_outline or not vim.api.nvim_win_is_valid(cur_outline) then
			local total_h = vim.api.nvim_win_get_height(box_win)
			local outline_h = calc_outline_height(total_h)
			local buf = vim.api.nvim_create_buf(false, true)
			cur_outline = vim.api.nvim_open_win(buf, false, {
				win = box_win,
				split = "below",
				height = outline_h,
			})
			vim.w[cur_outline].cocViewId = "OUTLINE"
			vim.bo[buf].buftype = "nofile"
			vim.bo[buf].bufhidden = "wipe"
			vim.wo[cur_outline].winfixheight = true
			vim.wo[cur_outline].winfixwidth = true

			-- 确保大纲排序按照代码在脚本中的顺序 (position)，并关闭光标自动跟随
			pcall(vim.fn["coc#config"], "outline.sortBy", "position")
			pcall(vim.fn["coc#config"], "outline.followCursor", false)

			-- 确保当前窗口是 code_win，以便 CocAction 获取正确的 buffer 符号
			vim.api.nvim_set_current_win(code_win)
			pcall(vim.fn.CocActionAsync, "showOutline", 1)
		end

		if on_ready then
			vim.defer_fn(function()
				local ow = M.get_outline_win() or cur_outline
				if ow and vim.api.nvim_win_is_valid(ow) then
					on_ready(ow)
				end
			end, 60)
		end
	end

	if not explorer then
		local snacks = require("snacks")
		-- 默认以当前文件所在 dir 打开；按 '.' (explorer_up) 可逐级查看父级 dir
		explorer = snacks.picker.explorer({
			cwd = target_dir,
			on_show = function(p)
				-- 保护 set_cwd：防止 CocTree / Outline 等辅助窗口触发 window-local DirChanged 将 explorer 错误拉扯回旧目录
				local orig_set_cwd = p.set_cwd
				p.set_cwd = function(self, cwd)
					local cur_win = vim.api.nvim_get_current_win()
					local cur_buf = vim.api.nvim_get_current_buf()
					local cur_file = vim.api.nvim_buf_get_name(cur_buf)
					if cur_win == M.get_outline_win() or cur_file:match("CocTree") or vim.bo[cur_buf].ft == "coctree" then
						return
					end
					orig_set_cwd(self, cwd)
				end

				setup_outline(p.layout.root.win)
				if code_file ~= "" and vim.fn.filereadable(code_file) == 1 then
					vim.defer_fn(function()
						M.reveal_file(p, code_file)
					end, 50)
				end
			end,
			on_close = function()
				local ow = M.get_outline_win()
				if ow then
					pcall(vim.api.nvim_win_close, ow, true)
				end
			end,
		})
	else
		local Tree = require("snacks.explorer.tree")
		if explorer:cwd() ~= target_dir and not Tree:in_cwd(explorer:cwd(), code_file) then
			explorer:set_cwd(target_dir)
		end
		setup_outline(explorer.layout.root.win)
		if code_file ~= "" and vim.fn.filereadable(code_file) == 1 then
			M.reveal_file(explorer, code_file)
		end
	end
end

function M.toggle_sidebar()
	local explorer = M.get_explorer()
	local outline_win = M.get_outline_win()
	if explorer or outline_win then
		M.close_sidebar()
	else
		M.open_sidebar()
	end
end

function M.focus_outline()
	local outline_win = M.get_outline_win()
	local cur_win = vim.api.nvim_get_current_win()

	-- 如果当前已经聚焦在 outline 窗口上，再次触发则返回上一个代码编辑窗口
	if outline_win and cur_win == outline_win then
		M.jump_to_code()
		return
	end

	if outline_win then
		M.last_code_win = cur_win
		vim.api.nvim_set_current_win(outline_win)
	else
		M.open_sidebar(function(ow)
			M.last_code_win = cur_win
			vim.api.nvim_set_current_win(ow)
		end)
	end
end

function M.setup_keymaps(bufnr)
	local opts = { buffer = bufnr, silent = true, noremap = true }
	-- <localleader>e 开关整个侧边栏（Snacks Explorer + CocOutline）
	vim.keymap.set("n", "<localleader>e", function()
		M.toggle_sidebar()
	end, vim.tbl_extend("force", opts, { desc = "Toggle Snacks Explorer + CocOutline" }))

	-- <localleader>o 聚焦到 Outline 窗口（方法/属性大纲），未打开时先打开再聚焦
	vim.keymap.set("n", "<localleader>o", function()
		M.focus_outline()
	end, vim.tbl_extend("force", opts, { desc = "Focus Outline (Methods/Properties)" }))

	-- 别名 <localleader>m (Members)
	vim.keymap.set("n", "<localleader>m", function()
		M.focus_outline()
	end, vim.tbl_extend("force", opts, { desc = "Focus Outline (Members Alias)" }))
end

-- 为所有 Godot 相关文件类型注册快捷键
vim.api.nvim_create_autocmd("FileType", {
	pattern = { "gd", "gdscript", "tscn", "scn", "tres", "gdshader", "gsl", "glsl" },
	group = vim.api.nvim_create_augroup("GDScriptSidebarKeymaps", { clear = true }),
	callback = function(args)
		M.setup_keymaps(args.buf)
	end,
})

-- 针对 CocTree (Outline 树窗口) 的专用快捷键映射
vim.api.nvim_create_autocmd("FileType", {
	pattern = "coctree",
	group = vim.api.nvim_create_augroup("CocTreeOutlineCustomKeys", { clear = true }),
	callback = function(args)
		local opts = { buffer = args.buf, silent = true, noremap = true }

		-- <leader><Tab> 与 <Space><Tab>：在 Outline 中直接回到代码编辑区域
		vim.keymap.set("n", "<leader><Tab>", function()
			M.jump_to_code()
		end, vim.tbl_extend("force", opts, { desc = "Return to Code Editor from Outline" }))

		vim.keymap.set("n", "<Space><Tab>", function()
			M.jump_to_code()
		end, vim.tbl_extend("force", opts, { desc = "Return to Code Editor from Outline" }))

		-- <localleader>e：在 Outline 中关闭侧边栏
		vim.keymap.set("n", "<localleader>e", function()
			M.toggle_sidebar()
		end, vim.tbl_extend("force", opts, { desc = "Toggle Sidebar" }))

		-- <localleader>o：在 Outline 中跳回代码区
		vim.keymap.set("n", "<localleader>o", function()
			M.jump_to_code()
		end, vim.tbl_extend("force", opts, { desc = "Return to Code Editor" }))
	end,
})

-- 监听 BufEnter/BufWinEnter：当代码编辑区切换到别的目录/文件时，实时更新聚焦 Snacks Explorer 和 CocOutline
vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter" }, {
	group = vim.api.nvim_create_augroup("GDScriptSidebarAutoFollow", { clear = true }),
	callback = function(args)
		local explorer = M.get_explorer()
		if not explorer then
			return
		end
		local buf = args.buf
		if vim.bo[buf].buftype ~= "" then
			return
		end
		local file = vim.api.nvim_buf_get_name(buf)
		if file == "" or vim.fn.filereadable(file) ~= 1 then
			return
		end
		local cur_win = vim.api.nvim_get_current_win()
		if vim.api.nvim_win_get_config(cur_win).relative ~= "" then
			return
		end
		if explorer:is_focused() or cur_win == M.get_outline_win() then
			return
		end
		M.last_code_win = cur_win
		vim.schedule(function()
			M.reveal_file(explorer, file)
			local ow = M.get_outline_win()
			if ow and vim.api.nvim_win_is_valid(ow) and (vim.bo[buf].ft == "gdscript" or vim.bo[buf].ft == "gd") then
				pcall(vim.fn.CocActionAsync, "showOutline", 1)
			end
		end)
	end,
})

-- 监听 VimResized 保持 6:4 比例及至少 8 行
vim.api.nvim_create_autocmd("VimResized", {
	group = vim.api.nvim_create_augroup("GDScriptSidebarResize", { clear = true }),
	callback = function()
		local explorer = M.get_explorer()
		local outline_win = M.get_outline_win()
		if explorer and outline_win and vim.api.nvim_win_is_valid(outline_win) then
			local box_win = explorer.layout.root.win
			if vim.api.nvim_win_is_valid(box_win) then
				local total_h = vim.api.nvim_win_get_height(box_win) + vim.api.nvim_win_get_height(outline_win)
				local new_h = calc_outline_height(total_h)
				if vim.api.nvim_win_get_height(outline_win) ~= new_h then
					pcall(vim.api.nvim_win_set_height, outline_win, new_h)
				end
			end
		end
	end,
})

return M

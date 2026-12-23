local M = {}
local groups
local api = vim.api
local fn = vim.fn
local windows = fn.has("win32") == 1

local function full_command(key, map)
	local rhs = map.rhs
	-- lazy.nvim initially exposes a loader callback instead of the command.
	if not rhs and map.expr == 1 and map.buffer == 0 then
		local id = vim.keycode(key)
		local name = vim.tbl_get(package.loaded, "lazy.core.handler", "handlers", "keys", "managed", id)
		local plugin = name and vim.tbl_get(package.loaded, "lazy.core.config", "plugins", name)
		rhs = plugin and vim.tbl_get(plugin, "_", "handlers", "keys", id, "rhs")
	end
	if type(rhs) ~= "string" then return "" end
	local cmd = rhs:match("^<[Cc][Mm][Dd]>(.-)<[Cc][Rr]>$") or rhs:match("^:(.-)<[Cc][Rr]>$")
	return cmd and ":" .. cmd or rhs
end

-- The picker returns to Normal mode. Other modes are for lookup only.
local reference_modes = { x = "Visual", i = "Insert" }

local function describe(item, group)
	local key, label = item[1], item[2]
	if item.when and not item.when() then return end

	if key:sub(1, 1) == ":" then
		if fn.exists(key:match("^:%w+")) ~= 2 then return end
		return { key = key, label = label or key, cmd = "" }
	end

	local mode = item.mode or group.mode or "n"
	local map = fn.maparg(key, mode, false, true)
	-- A disabled filetype mapping may expose an unrelated global key (e.g. Tab).
	if not map.lhs or ((group.ft or group.buffer) and map.buffer ~= 1) then return end

	return {
		key = key, label = label or map.desc or key, cmd = full_command(key, map),
		reference = reference_modes[mode],
	}
end

local function available_groups()
	local result = {}
	for i, group in ipairs(groups) do
		if not group.ft or vim.tbl_contains(group.ft, vim.bo.filetype) then
			local items = {}
			local rules = group.items
			local extra = group.by_ft and group.by_ft[vim.bo.filetype]
			if extra then rules = vim.list_extend(vim.list_slice(rules), extra) end
			for _, item in ipairs(rules) do
				local entry = describe(item, group)
				if entry then
					entry.rule, entry.group = item, group
					table.insert(items, entry)
				end
			end
			if #items > 0 then
				table.insert(result, {
					id = i, name = group.name, icon = group.icon, color = group.color,
					mode = group.mode, items = items,
				})
			end
		end
	end
	table.sort(result, function(a, b) return a.name:lower() < b.name:lower() end)
	return result
end

local function run(entry)
	if entry.key:sub(1, 1) == ":" then
		local command = entry.key:sub(2)
		-- On Windows, pass picker input over stdin instead of FZF_DEFAULT_COMMAND.
		if windows and command:match("^FzfLua ") then command = command .. " pipe_cmd=true" end
		vim.cmd(command)
	else
		-- Replay the mapping, including buffer-local callbacks and lazy.nvim stubs.
		api.nvim_feedkeys(vim.keycode(entry.key), "m", false)
	end
end

local function pad(text, width)
	return text .. string.rep(" ", math.max(0, width - fn.strdisplaywidth(text)))
end

-- Color only this picker's ANSI rows. Keep the original keys for execution.
local function palette()
	local colors = {}
	local names = { "Yellow", "Orange", "Green", "Purple", "Blue", "Normal", "Red", "Aqua", "Grey", "CsvViewCol8" }
	for _, name in ipairs(names) do
		local fg = api.nvim_get_hl(0, { name = name, link = false, create = false }).fg
		-- CSVView numbers columns from zero. Use column 9 even before CSVView loads.
		if name == "CsvViewCol8" and not fg then fg = 0xD8A657 end
		if fg then
			colors[name] = ("\27[38;2;%d;%d;%dm"):format(math.floor(fg / 65536), math.floor(fg / 256) % 256, fg % 256)
		end
	end
	return function(name, text)
		return (colors[name] or "") .. text .. "\27[0m"
	end
end

local function format_key(key, paint)
	local rank, prefix = 1, ""
	while key:match("^<leader>") or key:match("^<localleader>") do
		local leader = key:match("^<[^>]+>")
		rank = leader == "<localleader>" and 2 or 3
		prefix = prefix .. leader
		key = key:sub(#leader + 1)
	end
	local text = prefix ~= "" and prefix .. " " .. key or key
	local parts = {}
	if prefix ~= "" then
		table.insert(parts, paint(rank == 2 and "Orange" or "Yellow", prefix) .. " ")
	end
	local rest = key
	while rest ~= "" do
		local named = rest:match("^<[^>]+>")
		local token = named or rest:match("^[^<]+") or "<"
		table.insert(parts, paint(named and "Purple" or "Normal", token))
		rest = rest:sub(#token + 1)
	end
	local letters = key:lower():gsub("^[^a-z]+", "")
	local order = rank .. (letters ~= "" and letters or "~" .. key)
	return table.concat(parts) .. string.rep(" ", math.max(0, 20 - fn.strdisplaywidth(text))), order
end

local function by_key(a, b)
	if a.order == b.order then return a.index < b.index end
	return a.order < b.order
end

-- Keep the rendered pages in Neovim's private temp directory for this session.
-- fzf can read them directly without starting a headless Neovim on every switch.
local cache_dir = fn.tempname()
local cache = {}
local picker_opts
local read = windows and "type " or "cat "
local reload = "rebind(load)+reload-sync:" .. read
local root_title, prompt = "Commands", "Search >"

local function save_page(name, lines)
	if vim.deep_equal(cache[name], lines) then return end
	fn.writefile(lines, cache_dir .. "/" .. name, "S")
	cache[name] = lines
end

-- Keep IDs independent of row order. Hidden fields contain the action,
-- search scope, ID, opposite page and the matching parent page.
local function save_lists(name, heading, rows)
	local scope = name == "root" and "all" or name
	for _, suffix in ipairs({ "", "-rev" }) do
		local reverse = suffix ~= ""
		local other = reverse and "" or "-rev"
		local page = { "\t\t\t\t\t" .. heading }
		for i = 1, #rows do
			local row = rows[reverse and #rows - i + 1 or i]
			local action = row.open and row.open .. suffix or row.action
			table.insert(page, table.concat({
				action, scope .. suffix, row.id, name .. other, "root" .. other, row.text,
			}, "\t"))
		end
		save_page(name .. suffix, page)
	end
end

local function menu_pages()
	if fn.isdirectory(cache_dir) == 0 then
		fn.mkdir(cache_dir, "p")
		cache = {}
	end
	save_page("run", { "print(_run)+accept" })
	save_page("view", { "ignore" })

	local paint = palette()
	local separator = paint("Grey", " │ ")
	local root, all, entries, positions = {}, {}, {}, {}
	for index, group in ipairs(available_groups()) do
		local name = "page" .. group.id
		local open = "open" .. group.id
		local heading = root_title .. " > " .. group.name
		local category = pad(group.name, 14)
		local icon = paint(group.color or "Blue", group.icon or "")
		local count = #group.items .. (group.mode and " shortcuts" or " actions")
		local title = icon .. "  " .. category .. separator .. paint("Grey", count)
		local row = { open = open, id = group.id, text = title, order = "0" .. group.name:lower(), index = index }
		positions[heading] = index
		positions[index] = category .. " │ "
		save_page(open, { reload .. name })
		save_page(open .. "-rev", { reload .. name .. "-rev" })
		table.insert(root, row)
		table.insert(all, row)

		local page = {}
		for j, item in ipairs(group.items) do
			local id = group.id .. "." .. j
			local key, order = format_key(item.key, paint)
			local label = item.label:gsub("%c", " ")
			local tag = item.reference and ("[" .. item.reference .. "] ") or ""
			local line = key .. separator .. (item.reference and paint("Grey", tag) or "") .. paint("Blue", label)
			if item.cmd ~= "" then
				line = line .. string.rep(" ", math.max(0, 27 - fn.strdisplaywidth(tag .. label)))
					.. separator .. paint("CsvViewCol8", item.cmd:gsub("%c", " "))
			end
			local seq = #all + 1
			local action = item.reference and "view" or "run"
			table.insert(page, { id = id, action = action, text = line, order = order, index = seq })
			table.insert(all, { id = id, action = action, text = category .. separator .. line, order = order, index = seq })
			entries[id] = item
		end
		table.sort(page, by_key)
		save_lists(name, heading, page)
	end
	table.sort(all, by_key)
	save_lists("root", root_title, root)
	save_lists("all", "All commands", all)
	-- Comma updates the parent page for this picker. Reopen in default order.
	if cache.home then cache.home = fn.readfile(cache_dir .. "/home") end
	save_page("home", cache.root)
	return entries, positions
end

local header_ns = api.nvim_create_namespace("FzfWhichHeader")

local function hint_line(text)
	local chunks = {}
	for keys, label in text:gmatch("%[([^%]]+)%]([^%[]*)") do
		table.insert(chunks, { "[", "Grey" })
		for slash, key in keys:gmatch("(/?)([^/]+)") do
			if slash ~= "" then table.insert(chunks, { slash, "Grey" }) end
			table.insert(chunks, { key, #key == 1 and "Normal" or "Purple" })
		end
		table.insert(chunks, { "]" .. label, "Grey" })
	end
	table.insert(chunks, { " " })
	return { width = fn.strdisplaywidth(text), chunks = chunks }
end

local list_hints = {
	hint_line("[j/k]Move  [l]Open/Run  [h]Back  [z]Search  [,]Sort  [Esc]Close"),
	hint_line("[j/k]Move  [l]Run  [h]Back  [z]Search  [,]Sort"),
	hint_line("[j/k]  [l]  [h]  [z]  [,]Sort"),
	hint_line("[z]Search  [,]Sort"), hint_line("[z]Search"),
}
local search_hints = {
	hint_line("[Tab]List  [Enter]Select  [Ctrl-O]Back  [Esc]Close"),
	hint_line("[Tab]List  [Enter]Select  [Ctrl-O]Back"),
	hint_line("[Tab]  [Enter]  [Ctrl-O]"), hint_line("[Tab]List"),
}

local function attach_menu(ctx, positions)
	local parent
	api.nvim_buf_attach(ctx.bufnr, false, {
		on_lines = function(_, buf, _, first)
			if first > 1 then return end
			if not api.nvim_win_is_valid(ctx.winid) then return true end
			local lines = api.nvim_buf_get_lines(buf, 0, 2, false)
			local title = vim.trim(lines[1] or "")
			local second = lines[2] or ""
			if title == "" then return end

			-- fzf may repaint the title before the rows, especially after a search.
			if positions[title] then
				parent = positions[title]
			elseif parent and title == root_title then
				if second:find(positions[#positions], 1, true) then
					parent = #positions - parent + 1
				elseif not second:find(positions[1], 1, true) then
					return
				end
				-- The root list starts at row one. Send Down directly to this picker.
				if parent > 1 then
					api.nvim_chan_send(vim.b[buf].terminal_job_id, string.rep("\27[B", parent - 1))
				end
				parent = nil
			end

			local hints = vim.startswith(second, prompt) and search_hints or list_hints
			local space = api.nvim_win_get_width(ctx.winid) - fn.strdisplaywidth(title) - 4
			local help = {}
			for _, hint in ipairs(hints) do
				if hint.width <= space then
					help = hint.chunks
					break
				end
			end
			api.nvim_buf_set_extmark(buf, header_ns, 0, 0, {
				id = 1,
				virt_text = help,
				virt_text_pos = "right_align",
			})
		end,
	})
end

local function picker_options()
	local list = "hide-input+rebind(h,j,k,l,z,J,K)+rebind(,)"
	local search = "show-input+unbind(h,j,k,l,z,J,K)+unbind(,)"
		.. "+unbind(load)+reload-sync:" .. read .. "{2}"
	local choose = "transform:" .. read .. "{1}"
	local back = reload .. "home"
	local reverse = "unbind(load)+reload-sync:" .. read .. "{5} > home && " .. read .. "{4}"

	return require("fzf-lua.config").normalize_opts({
		prompt = prompt .. " ",
		winopts = { width = 0.76, height = 0.58, title = " FzfWhich ", title_pos = "center" },
		previewer = false,
		cwd = cache_dir,
		fzf_raw_args = "< root",
		keymap = {
			fzf = {
				-- Reset the filter on navigation, except when z expands the root search.
				load = "show-input+clear-query+" .. list .. "+first",
				j = "down", k = "up", l = choose, h = back,
				[","] = reverse,
				z = search, tab = list, enter = choose, ["ctrl-o"] = back, q = "put",
			},
		},
		fzf_opts = {
			["--layout"] = "reverse",
			["--no-multi"] = true,
			["--no-input"] = true,
			["--ansi"] = true,
			["--no-sort"] = true,
			["--header-first"] = true,
			["--header-lines"] = 1,
			["--delimiter"] = [[\t]],
			["--with-nth"] = "6..",
			["--accept-nth"] = "3",
		},
	}, {}, "FzfWhich")
end

function M.open()
	local buf, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
	local entries, positions = menu_pages()

	-- Normalize once (including fzf --version), then isolate each picker's state.
	picker_opts = picker_opts or picker_options()
	if not picker_opts then return end
	local opts = vim.deepcopy(picker_opts)
	-- Register uppercase bindings after fzf-lua normalizes key names to lowercase.
	opts.keymap.fzf.J = "down+down+down+down+down"
	opts.keymap.fzf.K = "up+up+up+up+up"
	opts.winopts.on_create = function(ctx) attach_menu(ctx, positions) end
	opts.actions = {
		_run = function(selected)
			local entry = entries[selected[1]]
			if not entry or entry.reference then return end
			vim.schedule(function()
				if api.nvim_get_current_win() ~= win or api.nvim_get_current_buf() ~= buf then return end
				if describe(entry.rule, entry.group) then
					run(entry)
				else
					vim.notify("This action is no longer available", vim.log.levels.WARN)
				end
			end)
		end,
	}
	require("fzf-lua").fzf_exec("", opts)
end

-- Menu rules: { key or :command, optional label, when = optional predicate }.
-- Only existing mappings / commands are shown. Omit the label to use desc.
-- mode = "x" or "i" lists Visual or Insert shortcuts without running them.
-- ft limits a group to filetypes and buffer-local mappings. by_ft adds per-filetype rules.
-- Categories are sorted by name and their items by shortcut.
local L, B = "<leader>", "<localleader>"
groups = {
	{
		name = "CSV View", icon = "", color = "Green",
		ft = { "csv", "tsv" },
		items = {
			{ B .. "," }, { B .. "w" },
			{ ":CsvViewInfo", "Inspect CSV Settings", when = function()
				return vim.b.csvview_info ~= nil
			end },
			{ "<Tab>", "Next Field" }, { "<S-Tab>", "Previous Field" },
			{ B .. "c" }, { B .. "d" }, { B .. "D" }, { B .. "y" }, { B .. "v" },
			{ B .. "l", "Column Width +1" }, { B .. "L", "Column Width +4" },
			{ B .. "h", "Column Width -1" }, { B .. "H", "Column Width -4" },
			{ B .. "=", "Auto Column Width" }, { B .. "f", "Full Column Width" },
		},
	},
	{
		name = "Godot", icon = "", color = "Blue",
		ft = { "gdscript", "gd" },
		items = {
			{ B .. "e", "Open Snacks Explorer" }, { B .. "fs", "Locate File in Godot" },
			{ B .. "r", "Run Current Scene" }, { B .. "b", "Insert Breakpoint" },
		},
	},
	{
		name = "Markdown", icon = "", color = "Aqua",
		ft = { "markdown", "mdx", "rmd" },
		items = {
			{ B .. "mr", "Toggle Markdown Rendering" }, { B .. "mR", "Restart Markdown Rendering" },
			{ B .. "h1", "Heading 1" }, { B .. "h2", "Heading 2" }, { B .. "h3", "Heading 3" },
			{ B .. "h4", "Heading 4" }, { B .. "h5", "Heading 5" }, { B .. "h6", "Heading 6" },
			{ B .. "ul", "Bullet List" }, { B .. "ol", "Ordered List" }, { B .. "qo", "Block Quote" },
			{ B .. "t", "Checked Task" }, { B .. "at", "Unchecked Task" },
		},
	},
	{
		name = "Git", icon = "", color = "Red",
		items = {
			{ L .. "lg" }, { L .. "gD" }, { L .. "gh" }, { L .. "gH" },
			{ L .. "gd" }, { L .. "gb" }, { L .. "gp" }, { "[c" }, { "]c" },
			{ L .. L .. "rs" }, { L .. L .. "rh" },
		},
	},
	{
		name = "FZF", icon = "", color = "Yellow",
		items = {
			{ L .. "?", "Open FzfWhich" },
			{ ":FzfLua keymaps", "Search All Keymaps" }, { ":FzfLua commands", "Search All Commands" },
			{ L .. "ff" }, { L .. "fb" }, { L .. "fs" }, { L .. "fh" }, { L .. "fl" },
			{ "<C-p>" }, { "<C-f>" }, { "<C-h>" }, { "<C-q>" }, { "<C-t>" },
		},
	},
	{
		name = "Noice", icon = "", color = "Yellow",
		items = {
			{ L .. "cmd", "Toggle Noice" }, { L .. "nd", "Dismiss Notifications" },
			{ L .. "nh", "Message History" }, { L .. "nl", "Last Message" },
			{ L .. "ne", "Error Messages" },
		},
	},
	{
		name = "Coc", icon = "", color = "Blue",
		items = {
			{ L .. "e", "Open Explorer" }, { "gd", "Go to Definition" }, { "gr", "Find References" },
			{ "gy", "Go to Type Definition" }, { "gi", "Go to Implementation" },
			{ L .. "rn", "Rename Symbol" }, { L .. "ca", "Code Actions" }, { L .. "f", "Format Selection" },
			{ "[g", "Previous Diagnostic" }, { "]g", "Next Diagnostic" }, { "[k", "Hover Documentation" },
			{ ":CocOutline", "Document Outline" }, { ":CocInfo", "Server Information" },
		},
	},
	{
		name = "Editor", icon = "", color = "Orange",
		items = {
			{ L .. "w", "Save File" }, { L .. "#", "Previous Buffer" }, { L .. "lz", "Plugin Manager" },
			{ L .. "<CR>", "Clear Search Highlight" }, { L .. "z", "Toggle Fold" },
			{ "co", "Toggle Comment" }, { L .. "Y", "Copy Line to Clipboard" },
			{ L .. "dd", "Delete Line Without Yanking" }, { L .. "cc", "Change Line Without Yanking" },
			{ L .. "o", "Insert Blank Line Below" }, { L .. "O", "Insert Blank Line Above" },
			{ "<A-i>", "Move Line Up" }, { "<A-k>", "Move Line Down" },
			{ L .. "sal", "Lowercase Word" }, { L .. "sau", "Uppercase Word" },
			{ L .. "sc", "Toggle Initial Case" }, { L .. "tt", "Four Spaces to Tab" },
			{ L .. "sdw", "Search Repeated Words" },
			{ "U", "Redo" }, { "R", "Toggle Macro Recording" },
			{ L .. "rc", "Edit Neovim Config (Unix)" }, { L .. "rv", "Edit Local .nvimrc" },
			{ L .. "fq", "Quit Without Saving" },
			{ L .. "W", "Save and Quit" }, { L .. "qq", "Quit" },
		},
	},
	{
		name = "Windows", icon = "", color = "Aqua",
		items = {
			{ L .. "<Tab>", "Next Window" }, { L .. "s<Tab>", "Swap Windows" },
			{ L .. "sj", "Split Below" }, { L .. "sl", "Split Right" },
			{ L .. L .. "sj", "Split Above" }, { L .. L .. "sl", "Split Left" },
			{ L .. L .. "h", "Focus Left" }, { L .. L .. "l", "Focus Right" },
			{ L .. L .. "k", "Focus Above" }, { L .. L .. "j", "Focus Below" },
			{ "<Up>", "Increase Height" }, { "<Down>", "Decrease Height" },
			{ L .. "rwv", "Move Last Window to Top" }, { L .. "rwh", "Move Last Window to Left" },
			{ L .. L .. "qh", "Close Window Left" }, { L .. L .. "ql", "Close Window Right" },
			{ L .. L .. "qk", "Close Window Above" }, { L .. L .. "qj", "Close Window Below" },
			{ "qs", "Keep Current Window Only" },
		},
	},
	{
		name = "Tabs", icon = "", color = "Purple",
		items = {
			{ "ta", "New Tab" }, { "tA", "Current Buffer in New Tab" },
			{ "th", "Previous Tab" }, { "tl", "Next Tab" },
			{ "tmh", "Move Tab Left" }, { "tml", "Move Tab Right" },
		},
	},
	{
		name = "Multi Cursor", icon = "", color = "Yellow",
		items = {
			{ L .. "m", "Toggle Cursor" }, { L .. L .. "m", "Enable or Clear Cursors" },
			{ L .. "am", "Add Cursor Below" }, { L .. "aM", "Add Cursor Above" },
			{ L .. "sm", "Skip Line Below" }, { L .. "sM", "Skip Line Above" },
			{ L .. "nm", "Add Next Match" }, { L .. "nM", "Add Previous Match" },
		},
	},
	{
		name = "Motion & Marks", icon = "", color = "Green",
		items = {
			{ "s", "Leap Forward" }, { "S", "Leap Backward" },
			{ "f", "Find Character Forward" }, { "F", "Find Character Backward" },
			{ "t", "Jump Before Character" }, { "T", "Jump After Character" },
			{ "J", "Down 7 Screen Lines" }, { "K", "Up 7 Screen Lines" },
			{ "W", "Forward 5 Words" }, { "B", "Back 5 Words" },
			{ L .. "yb", "Last Selection Start" }, { L .. "ye", "Last Selection End" },
			{ L .. "je", "Previous Change" },
			{ "gm", "Jump to Mark" }, { "ga", "Align" }, { "gA", "Align with Preview" },
			{ "<kPlus>" }, { "<kMinus><kMinus>" }, { "<kMinus>m" }, { "<kMinus>M" },
			{ "<kMinus>c" }, { "<kMinus>," }, { "<kMinus>C" },
		},
	},
	{
		name = "Tree-sitter", icon = "", color = "Green", mode = "x", buffer = true,
		items = {
			{ "<CR>", "Start Node Selection", mode = "n" },
			{ "<CR>", "Expand Node" }, { "<S-CR>", "Expand Scope" }, { "<BS>", "Shrink Node" },
		},
	},
	{
		name = "Visual", icon = "󰒉", color = "Purple", mode = "x",
		items = {
			{ "Y", "Copy to Clipboard" }, { "ki", "Match at Line End" },
			{ L .. "tt", "Four Spaces to Tab" },
		},
	},
	{
		name = "Snippets", icon = "", color = "Aqua", mode = "i", buffer = true,
		-- Common and GDScript share the quote and trailing-comma mappings.
		items = {
			{ '"', "Double Quotes" }, { "\\(", "Parentheses" },
			{ "\\[", "Brackets" }, { "\\{", "Braces" },
			{ ",,", "Append Comma" }, { ',"', "Quotes + Comma" },
			{ ",(", "Parens + Comma" }, { ",[", "Brackets + Comma" },
			{ ",{", "Braces + Comma" }, { ",.(", "Quoted Arg + Comma" },
		},
		by_ft = {
			lua = {
				{ ",F", "Function" }, { ",lf", "Local Function" },
				{ ",if", "If Block" }, { ",i1", "Inline If" }, { ",<l", "Literal <leader>" },
				{ ",f", "Next Placeholder" }, { ",a", "Space + Placeholder" },
			},
			markdown = {
				{ ",1", "Heading 1" }, { ",2", "Heading 2" }, { ",3", "Heading 3" },
				{ ",4", "Heading 4" }, { ",5", "Heading 5" }, { ",6", "Heading 6" },
				{ ",b", "Bold" }, { ",c", "Code Block" }, { ",i", "Inline Code" },
				{ ",l", "Link" }, { ",p", "Image" }, { ",s", "Horizontal Rule" },
				{ ",S", "Strikethrough" }, { ",t", "Task Checkbox" },
				{ ",f", "Next Placeholder" }, { ",a", "Space + Placeholder" },
			},
			gdscript = {
				{ "(", "Parens, Type Inside" }, { ")", "Parens, Type After" },
				{ "[", "Brackets" }, { "{", "Braces" },
				{ "\\v", "Void Return Type" }, { "\\p", "Print" },
				{ "\\cl", "Class Name" }, { "\\re", "RESULT.Err" }, { "\\b", "Breakpoint" },
				{ "|p", "gm.plr" }, { "|uc", "ut.cmn" }, { "|us", "ut.ch" },
			},
		},
	},
}

return M

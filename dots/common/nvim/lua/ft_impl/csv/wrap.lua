local api = vim.api
local views = require("csvview.view")
local ns = api.nvim_create_namespace("csv_extmark")
local border = "CsvViewDelimiter"

local min_text_width, max_text_width, target_lines = 16, 32, 2

-- Use csvview's measured display widths; no extra scan of the records.
local function column_width(view, col, header, count)
	local minimum = math.max(2, col <= count and header[col - 1].display_width or 0)
	local content = view.metrics:column_width(col) or 0
	local width = view.wrap_widths[col]
	if width == "full" then
		width = content
	elseif not width then
		local target = math.max(min_text_width, math.ceil(content / target_lines))
		width = math.min(content, target, max_text_width)
	end
	return math.max(minimum, width), minimum
end

local function column_widths(view)
	local header, count = view.metrics:_segments(view.header_lnum or 1)
	local widths = {}
	for col = 1, view.metrics:column_count() do
		widths[col] = column_width(view, col, header, count)
	end
	return widths
end

-- extmarks use byte offsets; a Japanese character can occupy two screen cells.
local function split_cell(text, width)
	local parts = {}
	local start, pos, used = 1, 1, 0
	local function push()
		parts[#parts + 1] = { text = text:sub(start, pos - 1), offset = start - 1, width = used }
		start, used = pos, 0
	end
	for _, char in ipairs(vim.fn.split(text, [[\zs]])) do
		local size = api.nvim_strwidth(char)
		if used > 0 and used + size > width then push() end
		used, pos = used + size, pos + #char
	end
	push()
	return parts
end

local function row_layout(view, lnum, widths, cursor)
	local text = api.nvim_buf_get_lines(view.bufnr, lnum - 1, lnum, false)[1]
	local _, _, skipped = view.metrics:line_info(lnum)
	local segments, count = view.metrics:_segments(lnum)
	if count == 0 then return end

	local cells, height, active = {}, 1, 1
	for i = 1, skipped + count do
		local seg = i > skipped and segments[i - skipped - 1] or nil
		local start, stop = seg and seg.offset or 0, seg and seg.end_offset or 0
		local value = text:sub(start + 1, stop)
		local width = widths[i] or 2
		local size = seg and seg.display_width or 0
		local parts = size <= width and { { text = value, offset = 0, width = size } }
			or split_cell(value, width)
		cells[i] = {
			start = start, stop = stop, parts = parts, width = width, size = size,
			color = "CsvViewCol" .. ((i - 1) % 9), number = seg and seg.is_number ~= 0,
		}
		height = math.max(height, #parts)
		if cursor and cursor >= start and cursor <= stop then
			for k, part in ipairs(parts) do
				if start + part.offset <= cursor then active = k end
			end
		end
	end

	return { cells = cells, height = height, active = active, skipped = skipped, length = #text, cursor = cursor }
end

-- Neovim scrolls by raw columns, including concealed bytes. Translate the
-- cursor row's offset into screen cells for the header and other records.
local function visible_scroll(layout, left)
	if not layout or left == 0 then return left end
	local hidden, x = 0, 0
	for _, cell in ipairs(layout.cells) do
		local part = cell.parts[layout.active]
		local shown = part and part.width or 0
		local pad = cell.width - shown
		local prefix = 0
		for k = 1, math.min(layout.active - 1, #cell.parts) do
			prefix = prefix + cell.parts[k].width
		end
		local start = x + (cell.number and pad or 0)
		hidden = hidden + math.min(prefix, math.max(0, left - start))
			+ math.min(cell.size - prefix - shown, math.max(0, left - start - prefix - shown))
		x = x + cell.size + pad + 1
		if x >= left then break end
	end
	return left - hidden
end

local function crop(text, skip)
	if skip == 0 then return text end
	local pos = 1
	for _, char in ipairs(vim.fn.split(text, [[\zs]])) do
		skip = skip - api.nvim_strwidth(char)
		pos = pos + #char
		if skip <= 0 then return string.rep(" ", -skip) .. text:sub(pos) end
	end
	return ""
end

local function render_row(view, row, layout, scroll, overlay, shift)
	if not layout then return views.View.render_lines(view, row + 1, row + 1) end
	local cells, height, active = layout.cells, layout.height, layout.active
	local function mark(offset, opts)
		opts.undo_restore = false
		api.nvim_buf_set_extmark(view.bufnr, ns, row, offset, opts)
	end

	-- Only a physical line can hold the cursor. Put the other slices above
	-- and below that line so navigating through a cell keeps the text in order.
	local above, below = {}, {}
	for k = 1, height do
		local chunks, skip = {}, scroll
		for i, cell in ipairs(cells) do
			local part = cell.parts[k]
			local value = part and part.text or ""
			local pad = string.rep(" ", math.max(0, cell.width - (part and part.width or 0)))
			if k ~= active or overlay or shift > 0 or i <= layout.skipped then
				local padded = cell.number and pad .. value or value .. pad
				if skip < cell.width then
					chunks[#chunks + 1] = { crop(padded, skip), cell.color }
				end
				if i ~= #cells and skip <= cell.width then chunks[#chunks + 1] = { "│", border } end
				skip = math.max(0, skip - cell.width - 1)
			end
			if k == active and not overlay and i > layout.skipped then
				local first = cell.start + (part and part.offset or 0)
				local last = first + #value
				if first > cell.start then mark(cell.start, { end_col = first, conceal = "" }) end
				if last < cell.stop then mark(last, { end_col = cell.stop, conceal = "" }) end
				if first < last then mark(first, { end_col = last, hl_group = cell.color }) end
				if pad ~= "" then
					mark(cell.number and cell.start or cell.stop, {
						virt_text = { { pad } }, virt_text_pos = "inline", right_gravity = not cell.number,
					})
				end
				if i ~= #cells then
					mark(cell.stop, { end_col = cells[i + 1].start, hl_group = border, conceal = "│" })
				end
			end
		end
		if k < active then above[#above + 1] = chunks
		elseif k > active then below[#below + 1] = chunks
		elseif overlay then
			mark(0, { end_col = layout.length, conceal = "", virt_text = chunks, virt_text_win_col = 0 })
		elseif shift > 0 then
			mark(layout.cursor, { virt_text = { { string.rep(" ", shift) } }, virt_text_pos = "inline", right_gravity = false })
			mark(0, { virt_text = chunks, virt_text_win_col = 0, priority = 300 })
		elseif #chunks > 0 then mark(0, { virt_text = chunks, virt_text_pos = "inline", right_gravity = false }) end
	end
	if #above > 0 then mark(0, { virt_lines = above, virt_lines_above = true }) end
	if #below > 0 then mark(0, { virt_lines = below }) end
	if row + 1 == view.header_lnum then mark(0, { line_hl_group = "CsvViewHeaderLine" }) end
	view:_mark_rendered(row + 1, 2)
end

-- Reuse csvview's parser, viewport cache, edit invalidation and sticky header.
-- Override only this buffer's renderer until the next toggle or detach.
local function wrapped_renderer()
	local widths, width, tick, cursor, current, max_scroll
	local scroll, left, shift = 0, 0, 0
	return function(view, first, last)
		local win = api.nvim_get_current_win()
		-- Extmarks are buffer-local. In a split, use the focused pane's layout.
		if view.wrap_window == win or not widths then
			local available = api.nvim_win_get_width(win) - vim.fn.getwininfo(win)[1].textoff
			local changed = api.nvim_buf_get_changedtick(view.bufnr)
			local reflow = width ~= available or tick ~= changed
			if reflow then
				local new = column_widths(view)
				if not vim.deep_equal(widths, new) then view:clear() end
				widths, width, tick = new, available, changed
				local total = #widths - 1
				for _, w in ipairs(widths) do total = total + w end
				max_scroll = math.max(0, total - width)
			end
			local pos = api.nvim_win_get_cursor(win)
			local moved = not cursor or pos[1] ~= cursor[1] or pos[2] ~= cursor[2]
			if cursor and moved then
				view:invalidate_range(cursor[1], cursor[1])
				if pos[1] ~= cursor[1] then view:invalidate_range(pos[1], pos[1]) end
			end
			if moved or reflow then
				cursor = pos
				current = row_layout(view, pos[1], widths, pos[2])
			end
			local raw = vim.fn.winsaveview().leftcol
			local offset = visible_scroll(current, raw)
			-- The raw line may scroll even when every displayed column fits.
			-- Compensate at the cursor and paint the slice at its visual origin.
			local extra = math.max(0, offset - max_scroll)
			offset = offset - extra
			if offset ~= scroll or raw ~= left or shift ~= extra then
				scroll, left, shift = offset, raw, extra
				view:clear()
			end
		end
		for lnum = first, math.min(last, api.nvim_buf_line_count(view.bufnr)) do
			if not view:_already_rendered(lnum) then
				local focused = cursor[1] == lnum
				local layout = focused and current or row_layout(view, lnum, widths)
				render_row(view, lnum - 1, layout, scroll, left > 0 and not focused, focused and shift or 0)
			end
		end
	end
end

api.nvim_create_autocmd({ "WinEnter", "BufWinEnter" }, {
	callback = function()
		local view = views.get(0)
		if view and view.wrap_window then view.wrap_window = api.nvim_get_current_win() end
	end,
})

local function resize(action)
	local view = views.get(0)
	if not view or not view.wrap_window then return end
	local metrics = view.metrics
	metrics:flush()
	local pos = api.nvim_win_get_cursor(0)
	local col = require("csvview.query").field_at(metrics, pos[1], pos[2])
	if not col then return end

	if action == "auto" then
		view.wrap_widths[col] = nil
	elseif action == "full" then
		view.wrap_widths[col] = "full"
	else
		local header, count = metrics:_segments(view.header_lnum or 1)
		local current, minimum = column_width(view, col, header, count)
		view.wrap_widths[col] = math.max(minimum, current + action)
	end
	view.render_lines = wrapped_renderer()
	view:clear()
	vim.cmd("redraw!")
end

local resize_keys = { l = 1, L = 4, h = -1, H = -4, ["="] = "auto", f = "full" }

local function resize_maps(buf, enabled)
	vim.b[buf].csv_wrap_resize = enabled or nil
	for key, action in pairs(resize_keys) do
		local lhs = "<localleader>" .. key
		if enabled then
			vim.keymap.set("n", lhs, function() resize(action) end, {
				buffer = buf, desc = "CSV Column Width " .. action,
			})
		else
			pcall(vim.keymap.del, "n", lhs, { buffer = buf })
		end
	end
end

api.nvim_create_autocmd("User", {
	pattern = "CsvViewDetach",
	callback = function(args)
		if vim.b[args.data].csv_wrap_resize then resize_maps(args.data, false) end
	end,
})

local function toggle()
	local view = views.get(0)
	if not view then
		vim.wo.wrap = not vim.wo.wrap
		return
	end
	vim.wo.wrap = false
	if view.wrap_window then
		view.render_lines, view.wrap_window = nil, nil
	else
		view.wrap_window = api.nvim_get_current_win()
		view.wrap_widths = view.wrap_widths or {}
		view.render_lines = wrapped_renderer()
	end
	resize_maps(view.bufnr, view.wrap_window ~= nil)
	view:clear()
	vim.cmd("redraw!")
end

return { toggle = toggle }

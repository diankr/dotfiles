local function select_field(include_delimiter)
	return function()
		require("csvview.textobject").field(0, { include_delimiter = include_delimiter })
		-- csvview stops on the last character, which exclusive selection skips.
		if vim.o.selection == "exclusive" and vim.fn.mode() == "v" then
			vim.cmd("normal! l")
		end
	end
end

local function set_colors()
	local set = vim.api.nvim_set_hl
	local function foreground(name)
		return vim.api.nvim_get_hl(0, { name = name, link = false, create = false }).fg
	end

	local columns = {
		"#EBDBB2", "#FABD2F", "#8EC07C",
		"#85B7A3", "#D3869B", "#D4BE98",
		"#7DAEA3", "#A9B665", "#D8A657",
	}
	-- Gruvbox loads Markdown highlights only when a Markdown file is opened.
	for level, color in ipairs({ "Red", "Orange", "Yellow", "Green", "Blue", "Purple" }) do
		columns[level + 1] = foreground("RenderMarkdownH" .. level)
			or foreground("markdownH" .. level)
			or foreground(color)
			or columns[level + 1]
	end
	for i, color in ipairs(columns) do
		local group = "CsvViewCol" .. (i - 1)
		set(0, group, { fg = color })
		-- Neovim's CSV and TSV syntax uses separate groups for quoted fields.
		set(0, "csvCol" .. (i - 1), { link = group })
		set(0, "escCsvCol" .. (i - 1), { link = group })
	end

	set(0, "CsvViewDelimiter", { fg = "#665C54" })
	set(0, "CsvViewHeaderLine", { bg = "#32302F", bold = true })
	set(0, "CsvViewStickyHeaderSeparator", { fg = "#928374" })
end

return {
	{
		"hat0uma/csvview.nvim",
		ft = { "csv", "tsv" },
		opts = {
			view = {
				display_mode = "border",
				sticky_header = { enabled = true },
			},
			keymaps = {
				{ "<Plug>(CsvField)", select_field(false), mode = "o" },
				{ "<Plug>(CsvFieldOuter)", select_field(true), mode = "o" },
				{ "<localleader>c", "c<Plug>(CsvField)", mode = "n", desc = "Change CSV Field" },
				{ "<localleader>d", "d<Plug>(CsvField)", mode = "n", desc = "Clear CSV Field" },
				{ "<localleader>D", "d<Plug>(CsvFieldOuter)", mode = "n", desc = "Delete CSV Field" },
				{ "<localleader>y", "y<Plug>(CsvField)", mode = "n", desc = "Yank CSV Field" },
				{ "<localleader>v", select_field(false), mode = "n", desc = "Select CSV Field" },

				jump_next_field_start = { "<Tab>", mode = { "n", "x" } },
				jump_prev_field_start = { "<S-Tab>", mode = { "n", "x" } },
			},
		},
		config = function(_, opts)
			local csvview = require("csvview")
			csvview.setup(opts)

			set_colors()
			vim.api.nvim_create_autocmd("ColorScheme", { callback = set_colors })

			vim.api.nvim_create_autocmd("FileType", {
				pattern = { "csv", "tsv" },
				callback = function(args)
					vim.keymap.set("n", "<localleader>,", "<cmd>CsvViewToggle<CR>", {
						buffer = args.buf, desc = "Toggle CSV View",
					})
					vim.api.nvim_buf_create_user_command(args.buf, "CsvWrap", function()
						require("ft_impl.csv.wrap").toggle()
					end, { desc = "Toggle CSV Line Wrapping" })
					vim.keymap.set("n", "<localleader>w", "<cmd>CsvWrap<CR>", {
						buffer = args.buf, desc = "Toggle CSV Line Wrapping",
					})
					csvview.enable(args.buf)
				end,
			})
		end,
	},
}

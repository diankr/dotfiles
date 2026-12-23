return {
	{
		"MeanderingProgrammer/render-markdown.nvim",
		ft = { "markdown", "mdx", "rmd" },
		dependencies = {
			"nvim-treesitter/nvim-treesitter",
			"nvim-tree/nvim-web-devicons",
		},
		opts = {
			preset = "none",
			-- file_types = { "markdown" },
			heading = {
				icons = { "", "", "", "", "", "" },
				signs = { "" },
				position = "inline",
				border = false,
				border_virtual = true,
				left_pad = 0,
				render_modes = true,
				backgrounds = { "NONE","NONE","NONE","NONE","NONE","NONE", },
			},
			code = {
				width = "block",
				highlight_inline = "RenderMarkdownCodeInline",
				-- border
				border = "thin",
				-- border = false,
				left_pad = 1,
				right_pad = 1,
				-- language
				language_icon = true,
				language_name = true,
				position = "right",
			},
			bullet = {
				icons = { "●", "○", "◆", "◇" }
			},
			checkbox = {
				enabled = true,
				bullet = false,
				unchecked = { icon = "󰄱 ", highlight = "RenderMarkdownUnchecked" },
				checked   = { icon = "󰄵 ", highlight = "RenderMarkdownChecked"  },
			},
			quote = {
				icon = "▍",
				highlight = "RenderMarkdownQuote6",
			},
			dash  = { icon = "─", width = "full" },
			pipe_table = {
				alignment_indicator = '─',
				border = { '╭', '┬', '╮', '├', '┼', '┤', '╰', '┴', '╯', '│', '─' },
			},
			anti_conceal = {
				enabled = true,
				ignore = {
					code_background = true,
					indent = true,
					sign = true,
					virtual_lines = true
				},
			},
		},
		config = function(_, opts)
			require("render-markdown").setup(opts)

			local function set_markdown_highlights()
				local set = vim.api.nvim_set_hl

				-- Bold & Italic
				set(0, "@markup.strong.markdown_inline", { fg = "#88B070", bold = true })
				set(0, "@markup.italic.markdown_inline", { fg = "#88B070", italic = true })
				set(0, "markdownBold", { fg = "#B6A06B", bold = true })
				set(0, "markdownItalic", { fg = "#B6A06B", italic = true })
				set(0, "markdownBoldItalic", { fg = "#B6A06B", bold = true, italic = true })

				-- sign icon color
				-- set(0, "RenderMarkdownH1", { fg = "#ebdbb2", bold = true })

				set(0, "RenderMarkdownQuote6", { fg = "#D3869B", bold = true })
				set(0, "RenderMarkdownBullet", { fg = "#948A79" })
				set(0, "RenderMarkdownUnchecked", { fg = "#FB4934" })
				set(0, "RenderMarkdownChecked", { fg = "#8EC07C" })

				-- Code block (#3C3836 at 50% opacity over #1D2021 -> #2D2C2B)
				set(0, "RenderMarkdownCode", { fg = "#EBDBB2", bg = "#2D2C2B" })
				set(0, "RenderMarkdownCodeInfo", { fg = "#EBDBB2", bg = "#2D2C2B" })
				set(0, "RenderMarkdownCodeBorder", { fg = "#A89984", bg = "#2D2C2B" })

				-- Inline code (keep existing #161819 bg, update fg to #8DA89C)
				set(0, "RenderMarkdownCodeInline", { fg = "#8DA89C", bg = "#161819" })
				set(0, "@markup.raw.markdown_inline", { fg = "#8DA89C", bg = "#161819" })
			end

			set_markdown_highlights()
			vim.api.nvim_create_autocmd("ColorScheme", {
				group = vim.api.nvim_create_augroup("RenderMarkdownHighlights", { clear = true }),
				callback = set_markdown_highlights,
			})
		end,
		keys = {
			-- { "<leader>mr", "<cmd>RenderMarkdown toggle<CR>", desc = "render-markdown: Toggle" },
			-- { "<leader>mR", "<cmd>RenderMarkdown restart<CR>", desc = "render-markdown: Restart" },
		},
	},
}

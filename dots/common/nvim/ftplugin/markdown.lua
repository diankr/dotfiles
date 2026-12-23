-- Keep cursor line background consistent with buffer background
vim.opt_local.cursorlineopt = "number"

-- RenderMarkdown Toggle
vim.keymap.set("n", "<localleader>mr", "<cmd>RenderMarkdown toggle<CR>", { buffer = true, desc = "render-markdown: Toggle"} )
vim.keymap.set("n", "<localleader>mR", "<cmd>RenderMarkdown restart<CR>", { buffer = true, desc = "render-markdown: Restart"} )

-- Markdown Snippets
require("snippets.markdown")

-- Markdown Element Functions
require("ft_impl.markdown.set_element")


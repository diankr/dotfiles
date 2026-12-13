-- terminal 16 palette for :terminal buffer (Gruvbox Material)
local t = {
  [0]  = "#504945",
  [1]  = "#fb4934",
  [2]  = "#b8bb26",
  [3]  = "#fabd2f",
  [4]  = "#83a598",
  [5]  = "#d3869b",
  [6]  = "#8ec07c",
  [7]  = "#ebdbb2",
  [8]  = "#504945",
  [9]  = "#fb4934",
  [10] = "#b8bb26",
  [11] = "#fabd2f",
  [12] = "#83a598",
  [13] = "#d3869b",
  [14] = "#8ec07c",
  [15] = "#ebdbb2",
}

for i, hex in pairs(t) do
  vim.g["terminal_color_" .. i] = hex
end

-- Enable true color support before loading colorscheme
vim.opt.termguicolors = true
vim.env.NVIM_TUI_ENABLE_TRUE_COLOR = 1

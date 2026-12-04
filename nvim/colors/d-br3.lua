-- d-br3: colours from kitty/kitty.conf, so Neovim looks like the terminal around it.
-- The background stays transparent: kitty's opacity and niri's blur show through.

vim.cmd("highlight clear")
vim.g.colors_name = "d-br3"
vim.o.background = "dark"

local c = {
  fg = "#c8cbd6",       -- foreground / color7
  bright = "#e6e8ef",   -- color15
  dim = "#8a8fa3",      -- inactive tab
  comment = "#6b7190",
  muted = "#4a5068",    -- color8
  surface = "#2a2e3d",  -- color0
  raised = "#1a1d29",   -- selection foreground, used for popups and bars
  line = "#14161f",     -- cursor line, just above the background
  accent = "#e8899c",   -- selection / active tab
  red = "#e8708a",
  green = "#8fd4b0",
  yellow = "#e8c48a",
  orange = "#f0d4a6",
  blue = "#7aa2d8",
  magenta = "#c89ae0",
  cyan = "#7ccbd4",
  url = "#8ab4d8",
}

local groups = {
  -- Editor
  Normal = { fg = c.fg },
  NormalNC = { fg = c.fg },
  NormalFloat = { fg = c.fg, bg = c.raised },
  FloatBorder = { fg = c.muted, bg = c.raised },
  FloatTitle = { fg = c.accent, bg = c.raised, bold = true },
  Cursor = { fg = c.raised, bg = c.fg },
  CursorLine = { bg = c.line },
  CursorColumn = { bg = c.line },
  ColorColumn = { bg = c.line },
  LineNr = { fg = c.muted },
  CursorLineNr = { fg = c.accent, bold = true },
  SignColumn = {},
  FoldColumn = { fg = c.muted },
  Folded = { fg = c.dim, bg = c.line },
  EndOfBuffer = { fg = c.surface },
  NonText = { fg = c.muted },
  Whitespace = { fg = c.surface },
  WinSeparator = { fg = c.surface },
  Visual = { fg = c.raised, bg = c.accent },
  Search = { fg = c.raised, bg = c.yellow },
  IncSearch = { fg = c.raised, bg = c.accent },
  CurSearch = { fg = c.raised, bg = c.accent },
  Substitute = { fg = c.raised, bg = c.red },
  MatchParen = { fg = c.accent, bold = true, underline = true },
  StatusLine = { fg = c.fg, bg = c.raised },
  StatusLineNC = { fg = c.muted, bg = c.raised },
  TabLine = { fg = c.dim, bg = c.surface },
  TabLineFill = {},
  TabLineSel = { fg = c.raised, bg = c.accent, bold = true },
  WinBar = { fg = c.fg },
  WinBarNC = { fg = c.muted },
  Pmenu = { fg = c.fg, bg = c.raised },
  PmenuSel = { fg = c.raised, bg = c.accent },
  PmenuSbar = { bg = c.surface },
  PmenuThumb = { bg = c.muted },
  PmenuMatch = { fg = c.accent, bold = true },
  WildMenu = { fg = c.raised, bg = c.accent },
  Title = { fg = c.accent, bold = true },
  Directory = { fg = c.blue },
  ModeMsg = { fg = c.fg, bold = true },
  MoreMsg = { fg = c.green },
  Question = { fg = c.green },
  ErrorMsg = { fg = c.red },
  WarningMsg = { fg = c.yellow },
  SpecialKey = { fg = c.muted },
  Conceal = { fg = c.muted },
  QuickFixLine = { bg = c.surface },
  SpellBad = { sp = c.red, undercurl = true },
  SpellCap = { sp = c.yellow, undercurl = true },
  SpellLocal = { sp = c.cyan, undercurl = true },
  SpellRare = { sp = c.magenta, undercurl = true },

  -- Syntax
  Comment = { fg = c.comment, italic = true },
  Constant = { fg = c.orange },
  String = { fg = c.green },
  Character = { fg = c.green },
  Number = { fg = c.orange },
  Boolean = { fg = c.orange },
  Float = { fg = c.orange },
  Identifier = { fg = c.fg },
  Function = { fg = c.blue },
  Statement = { fg = c.magenta },
  Keyword = { fg = c.magenta },
  Conditional = { fg = c.magenta },
  Repeat = { fg = c.magenta },
  Label = { fg = c.magenta },
  Exception = { fg = c.red },
  Operator = { fg = c.cyan },
  PreProc = { fg = c.accent },
  Include = { fg = c.magenta },
  Type = { fg = c.yellow },
  StorageClass = { fg = c.magenta },
  Structure = { fg = c.yellow },
  Special = { fg = c.cyan },
  SpecialChar = { fg = c.cyan },
  Delimiter = { fg = c.dim },
  Tag = { fg = c.accent },
  Underlined = { fg = c.url, underline = true },
  Error = { fg = c.red },
  Todo = { fg = c.raised, bg = c.yellow, bold = true },
  Added = { fg = c.green },
  Changed = { fg = c.yellow },
  Removed = { fg = c.red },

  -- Treesitter
  ["@variable"] = { fg = c.fg },
  ["@variable.builtin"] = { fg = c.accent },
  ["@variable.parameter"] = { fg = c.bright },
  ["@variable.member"] = { fg = c.fg },
  ["@property"] = { fg = c.fg },
  ["@constant.builtin"] = { fg = c.orange },
  ["@module"] = { fg = c.yellow },
  ["@function.builtin"] = { fg = c.cyan },
  ["@constructor"] = { fg = c.yellow },
  ["@type.builtin"] = { fg = c.yellow },
  ["@string.escape"] = { fg = c.cyan },
  ["@string.special.url"] = { fg = c.url, underline = true },
  ["@punctuation"] = { fg = c.dim },
  ["@tag"] = { fg = c.accent },
  ["@tag.attribute"] = { fg = c.yellow },
  ["@tag.delimiter"] = { fg = c.dim },
  ["@markup.heading"] = { fg = c.accent, bold = true },
  ["@markup.strong"] = { bold = true },
  ["@markup.italic"] = { italic = true },
  ["@markup.link"] = { fg = c.blue },
  ["@markup.link.url"] = { fg = c.url, underline = true },
  ["@markup.raw"] = { fg = c.green },
  ["@markup.list"] = { fg = c.accent },
  ["@markup.quote"] = { fg = c.dim, italic = true },

  -- Diagnostics
  DiagnosticError = { fg = c.red },
  DiagnosticWarn = { fg = c.yellow },
  DiagnosticInfo = { fg = c.blue },
  DiagnosticHint = { fg = c.cyan },
  DiagnosticOk = { fg = c.green },
  DiagnosticUnderlineError = { sp = c.red, undercurl = true },
  DiagnosticUnderlineWarn = { sp = c.yellow, undercurl = true },
  DiagnosticUnderlineInfo = { sp = c.blue, undercurl = true },
  DiagnosticUnderlineHint = { sp = c.cyan, undercurl = true },
  DiagnosticUnderlineOk = { sp = c.green, undercurl = true },
  LspReferenceText = { bg = c.surface },
  LspReferenceRead = { bg = c.surface },
  LspReferenceWrite = { bg = c.surface },
  LspInlayHint = { fg = c.muted, italic = true },

  -- Diff
  DiffAdd = { bg = "#16261f" },
  DiffChange = { bg = "#1a2233" },
  DiffDelete = { fg = c.red, bg = "#2a1820" },
  DiffText = { bg = "#263452" },
}

for name, spec in pairs(groups) do
  vim.api.nvim_set_hl(0, name, spec)
end

-- Terminal buffers (:terminal) use the same palette as kitty.
local terminal = {
  "#2a2e3d", "#e8708a", "#8fd4b0", "#e8c48a", "#7aa2d8", "#c89ae0", "#7ccbd4", "#c8cbd6",
  "#4a5068", "#f08aa0", "#a6e3c4", "#f0d4a6", "#9bbbe6", "#d8b2ee", "#9edde4", "#e6e8ef",
}
for i, color in ipairs(terminal) do
  vim.g["terminal_color_" .. (i - 1)] = color
end

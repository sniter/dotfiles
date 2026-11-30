local palette = dofile(
    vim.fn.stdpath("config")
    .. "/lua/config/wallust-palette.lua"
)

vim.o.background = "dark"
vim.o.termguicolors = true

require("mini.base16").setup({
    palette = palette,
    use_cterm = false,
})

vim.g.colors_name = "wallust"

if true then return {} end

return {
    {
        "nvim-mini/mini.base16",
        lazy = false,
        priority = 1000,
        config = function() end,
    },

    {
        "LazyVim/LazyVim",
        opts = {
            colorscheme = "wallust",
        },
    },
}

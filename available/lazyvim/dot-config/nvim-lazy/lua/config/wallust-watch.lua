local M = {}
local watcher
local generation = 0

function M.stop()
    generation = generation + 1
    if watcher then
        watcher:stop()
        watcher:close()
        watcher = nil
    end
end

function M.setup()
    M.stop()

    local uv = vim.uv or vim.loop
    local path = vim.fn.stdpath("config") .. "/lua/config/wallust-palette.lua"
    local current_generation = generation
    local last_error

    local function report(err)
        vim.notify("Wallust palette watcher: " .. tostring(err), vim.log.levels.WARN)
    end

    -- Poll the file: filesystem events are not delivered reliably on every
    -- filesystem. Polling also follows palette files replaced by a rename.
    local err
    watcher, err = uv.new_fs_poll()
    if not watcher then
        report(err or "could not allocate watcher")
        return
    end

    local ok
    ok, err = watcher:start(path, 500, vim.schedule_wrap(function(poll_err)
        if current_generation ~= generation then
            return
        end
        if poll_err then
            if poll_err ~= last_error then
                report(poll_err)
            end
            last_error = poll_err
            return
        end
        last_error = nil

        if vim.g.colors_name == "wallust" then
            -- The colorscheme reads the palette with dofile(), bypassing Lua's
            -- require cache on every reload.
            local loaded, reload_err = pcall(vim.cmd.colorscheme, "wallust")
            if not loaded then
                report(reload_err)
                return
            end
            vim.cmd("redraw!")
        end
    end))

    if not ok then
        M.stop()
        report(err or "could not start watcher")
        return
    end

    vim.api.nvim_create_autocmd("VimLeavePre", {
        group = vim.api.nvim_create_augroup("WallustPaletteWatcher", { clear = true }),
        once = true,
        callback = M.stop,
    })
end

return M

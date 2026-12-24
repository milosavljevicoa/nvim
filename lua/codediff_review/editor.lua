-- Note editor: the floating markdown buffer used to write a new note and to
-- edit an existing one. It knows nothing about the store; callers persist the
-- text in `on_save`.
--
-- Typed text is never dropped silently: cancelling with unsaved changes asks
-- first, and a failing `on_save` leaves the float open with the text intact.

local ui = require("codediff_review.ui")

local M = {}

local function float_config(title)
    local width = math.min(80, math.floor(vim.o.columns * 0.6))
    local height = math.min(14, math.floor(vim.o.lines * 0.4))
    return {
        relative = "editor",
        width = width,
        height = height,
        row = math.floor((vim.o.lines - height) / 2),
        col = math.floor((vim.o.columns - width) / 2),
        style = "minimal",
        border = "rounded",
        title = " " .. title .. " ",
        title_pos = "center",
        footer = " ⏎ or :w save · q cancel ",
        footer_pos = "center",
    }
end

--- "lua/foo.lua · L10–12", for the float title.
--- @param file string repo-relative path
--- @param range table { start, ["end"] } (1-based)
--- @return string
function M.location_title(file, range)
    return ("%s · %s"):format(file, ui.range_label(range))
end

--- Open the editor float.
--- @param opts table
---   title   string  float title
---   text    string|nil  initial body; when absent the float starts in insert mode
---   on_save fun(text: string)  receives the body with trailing whitespace
---           trimmed. Not called for an empty body or on cancel.
function M.open(opts)
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].buftype = "acwrite" -- lets BufWriteCmd intercept :w
    -- :w fails with E32 on an unnamed buffer, even with a BufWriteCmd.
    vim.api.nvim_buf_set_name(buf, "codediff-review-note://" .. buf)
    vim.bo[buf].filetype = "markdown"
    if opts.text then
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(opts.text, "\n", { plain = true }))
    end
    vim.bo[buf].modified = false

    local win = vim.api.nvim_open_win(buf, true, float_config(opts.title))
    vim.wo[win].wrap = true
    vim.wo[win].linebreak = true

    local function close()
        if vim.api.nvim_win_is_valid(win) then
            vim.api.nvim_win_close(win, true)
        end
    end

    -- Returns whether the float is finished with and may close.
    local function save()
        local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n"):gsub("%s+$", "")
        if text == "" then
            ui.warn("Empty note, nothing saved.")
        else
            local ok, err = pcall(opts.on_save, text)
            if not ok then
                ui.notify("Could not save the note: " .. tostring(err), vim.log.levels.ERROR)
                return false
            end
        end
        vim.bo[buf].modified = false
        return true
    end

    local function cancel()
        if vim.bo[buf].modified and vim.fn.confirm("Discard this note text?", "&Discard\n&Keep editing", 2) ~= 1 then
            return
        end
        close()
    end

    local function map(lhs, rhs)
        vim.keymap.set("n", lhs, rhs, { buffer = buf, nowait = true, silent = true })
    end
    map("<CR>", function()
        if save() then
            close()
        end
    end)
    map("q", cancel)
    map("<Esc>", cancel)

    vim.api.nvim_create_autocmd("BufWriteCmd", {
        buffer = buf,
        callback = function()
            if save() then
                -- Deferred: closing here would make the `q` of :wq close the
                -- window underneath the float.
                vim.schedule(close)
            end
        end,
    })

    if opts.text then
        vim.api.nvim_win_set_cursor(win, { vim.api.nvim_buf_line_count(buf), 0 })
    else
        vim.cmd("startinsert")
    end
end

return M

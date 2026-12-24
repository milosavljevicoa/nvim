-- Note editor: the floating markdown buffer used to write a new note and to
-- edit an existing one. It knows nothing about the store; callers persist the
-- text in `on_save`.
--
-- Typed text is never dropped silently: cancelling with unsaved changes asks
-- first, and a failing `on_save` leaves the float open with the text intact.

local ui = require("codediff_review.ui")

local M = {}

local NS = vim.api.nvim_create_namespace("codediff-review-editor")
local PLACEHOLDER = "What should change, and why?"
local BORDER = 2 -- rows or columns the border adds

-- <CR> only saves in normal mode, so the hints follow the mode.
local INSERT_HINTS = ui.key_hints({ { "Esc", "then" }, { "⏎", "save" } })
local NORMAL_HINTS = ui.key_hints({ { "⏎", "save" }, { "q", "cancel" } })

-- Top-left corner for the float: under the lines being discussed, above them
-- when there is no room, centred when they are off screen or fill it.
local function position(width, height, range)
    local rows = vim.o.lines - vim.o.cmdheight - 1 -- statusline
    local centred = {
        row = math.max(0, math.floor((rows - height - BORDER) / 2)),
        col = math.max(0, math.floor((vim.o.columns - width - BORDER) / 2)),
    }
    if not range then
        return centred
    end
    local first = vim.fn.screenpos(0, range.start, 1)
    local last = vim.fn.screenpos(0, range["end"], 1)
    local col = math.max(0, math.min(math.max(first.col, last.col) - 1, vim.o.columns - width - BORDER))
    if last.row > 0 and last.row + height + BORDER <= rows then
        return { row = last.row, col = col }
    end
    if first.row > 0 and first.row - 1 >= height + BORDER then
        return { row = first.row - 1 - height - BORDER, col = col }
    end
    return centred
end

local function float_config(title, line_count, range)
    local width = math.min(80, math.floor(vim.o.columns * 0.6))
    local max_height = math.max(1, math.min(14, math.floor(vim.o.lines * 0.4)))
    local height = math.min(math.max(line_count + 2, 6), max_height)
    local corner = position(width, height, range)
    return {
        relative = "editor",
        width = width,
        height = height,
        row = corner.row,
        col = corner.col,
        style = "minimal",
        border = "rounded",
        title = title,
        title_pos = "left",
        footer = NORMAL_HINTS,
        footer_pos = "right",
    }
end

local function show_placeholder(buf)
    vim.api.nvim_buf_clear_namespace(buf, NS, 0, -1)
    if vim.api.nvim_buf_line_count(buf) == 1 and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "" then
        vim.api.nvim_buf_set_extmark(buf, NS, 0, 0, {
            virt_text = { { PLACEHOLDER, "CodeDiffReviewHelp" } },
            virt_text_pos = "overlay",
        })
    end
end

--- Float title: "New note  lua/foo.lua  L10–12".
--- @param action string "New note" or "Edit note"
--- @param file string repo-relative path
--- @param range table { start, ["end"] } (1-based)
--- @return table[] { text, highlight } chunks
function M.location_title(action, file, range)
    return {
        { (" %s %s "):format(ui.STATES.draft.icon, action), "CodeDiffReviewTitle" },
        { " " .. file .. " ", "CodeDiffReviewFile" },
        { " " .. ui.range_label(range) .. " ", "CodeDiffReviewRange" },
    }
end

--- Open the editor float.
--- @param opts table
---   title   string|table[]  float title, plain or as { text, highlight } chunks
---   range   table|nil  { start, ["end"] } lines of the current window to open
---           next to, so they stay readable; centred when absent
---   text    string|nil  initial body; when absent the float starts in insert mode
---   on_save fun(text: string)  receives the body with trailing whitespace
---           trimmed. Not called for an empty body or on cancel.
function M.open(opts)
    ui.ensure_highlights()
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

    local win = vim.api.nvim_open_win(buf, true, float_config(opts.title, vim.api.nvim_buf_line_count(buf), opts.range))
    vim.wo[win].wrap = true
    vim.wo[win].linebreak = true
    vim.wo[win].winhighlight = "FloatBorder:" .. ui.STATES.draft.hl
    show_placeholder(buf)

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

    vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
        buffer = buf,
        callback = function()
            show_placeholder(buf)
        end,
    })
    vim.api.nvim_create_autocmd({ "InsertEnter", "InsertLeave" }, {
        buffer = buf,
        callback = function(ev)
            if vim.api.nvim_win_is_valid(win) then
                local hints = ev.event == "InsertEnter" and INSERT_HINTS or NORMAL_HINTS
                vim.api.nvim_win_set_config(win, { footer = hints, footer_pos = "right" })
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

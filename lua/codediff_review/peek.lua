-- Peek: a read-only float with a note's full text, for notes whose end-of-line
-- text is cut off. It stays while the cursor is on the note and closes when the
-- cursor leaves it; opening it again enters it, to scroll or copy.

local store_api = require("codediff_review.store")
local ui = require("codediff_review.ui")

local M = {}

local MAX_WIDTH = 72
local MAX_HEIGHT = 16
local BORDER = 2 -- rows or columns the border adds
local GROUP = vim.api.nvim_create_augroup("CodeDiffReviewPeek", { clear = true })
local HINTS = ui.key_hints({ { "<leader>nn", "edit" }, { "<leader>nx", "delete" } })

-- The open peek: { win, id }, or nil.
local current

--- Close the peek, if one is open.
function M.close()
    vim.api.nvim_clear_autocmds({ group = GROUP })
    local win = current and current.win
    current = nil
    if win and vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_close(win, true)
    end
end

-- Under the note's lines, above them when there is no room, and under the cursor
-- when neither end is usable. Tied to buffer lines, so it follows scrolling.
local function anchor_to(range, height)
    vim.fn.winline() -- scrolls a cursor that just jumped into view, for screenpos()
    local below = vim.fn.screenpos(0, range["end"], 1).row
    local above = vim.fn.screenpos(0, range.start, 1).row
    local rows = vim.o.lines - vim.o.cmdheight - 1 -- statusline
    if below > 0 and below + height + BORDER <= rows then
        return { bufpos = { range["end"] - 1, 0 }, anchor = "NW", row = 1, col = 0 }
    end
    if above > height + BORDER then
        return { bufpos = { range.start - 1, 0 }, anchor = "SW", row = 0, col = 0 }
    end
    return { bufpos = { vim.fn.line(".") - 1, 0 }, anchor = "NW", row = 1, col = 0 }
end

local function close_when_leaving(source_win, source_buf, range)
    vim.api.nvim_create_autocmd({ "CursorMoved", "InsertEnter" }, {
        group = GROUP,
        buffer = source_buf,
        callback = function(ev)
            local line = vim.api.nvim_win_get_cursor(0)[1]
            if ev.event == "InsertEnter" or line < range.start or line > range["end"] then
                M.close()
            end
        end,
    })
    vim.api.nvim_create_autocmd("WinEnter", {
        group = GROUP,
        callback = function()
            local win = vim.api.nvim_get_current_win()
            if current and win ~= source_win and win ~= current.win then
                M.close()
            end
        end,
    })
    -- The diff moved on to another file, or closed.
    vim.api.nvim_create_autocmd("BufWinLeave", {
        group = GROUP,
        buffer = source_buf,
        callback = vim.schedule_wrap(M.close),
    })
end

--- Show a note next to its lines in the current window.
--- @param root string absolute repo root
--- @param id string note id
--- @param range table { start, ["end"] } (1-based) where the note is now
--- @param ordinal string|nil its place among the file's notes, e.g. "2 of 3"
function M.open(root, id, range, ordinal)
    if current and current.id == id and vim.api.nvim_win_is_valid(current.win) then
        vim.api.nvim_set_current_win(current.win)
        return
    end
    M.close()
    local note = store_api.get(store_api.load(root), id)
    if not note then
        ui.warn("This note no longer exists.")
        return
    end
    ui.ensure_highlights()

    local state = ui.state_of(root, note)
    local title = {
        { (" %s %s "):format(state.icon, state.label), state.hl },
        { ui.range_label(range) .. " ", "CodeDiffReviewRange" },
    }
    if ordinal then
        title[#title + 1] = { "· " .. ordinal .. " ", "CodeDiffReviewHelp" }
    end

    local lines = vim.split(note.text, "\n", { plain = true })
    local width = math.max(ui.chunks_width(title), ui.chunks_width(HINTS))
    for _, line in ipairs(lines) do
        width = math.max(width, vim.fn.strdisplaywidth(line) + 1) -- left padding
    end
    width = math.max(1, math.min(width, MAX_WIDTH, vim.o.columns - BORDER))

    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].filetype = "markdown"
    vim.bo[buf].modifiable = false

    local source_win, source_buf = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
    local config = vim.tbl_extend("error", anchor_to(range, #lines), {
        relative = "win",
        win = source_win,
        width = width,
        height = #lines,
        style = "minimal",
        border = "rounded",
        title = title,
        title_pos = "left",
        footer = HINTS,
        footer_pos = "right",
    })
    local win = vim.api.nvim_open_win(buf, false, config)
    ui.style_float(win, state.hl)

    -- Wrapped lines need more rows, which can change the side it fits on.
    local height = math.min(vim.api.nvim_win_text_height(win, {}).all, MAX_HEIGHT)
    vim.api.nvim_win_set_config(win, vim.tbl_extend("force", config, anchor_to(range, height), { height = height }))

    current = { win = win, id = id }
    for _, lhs in ipairs({ "q", "<Esc>" }) do
        vim.keymap.set("n", lhs, M.close, { buffer = buf, nowait = true, silent = true })
    end
    close_when_leaving(source_win, source_buf, range)
end

return M

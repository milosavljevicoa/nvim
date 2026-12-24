-- Annotation runtime for codediff review notes (spec 02).
--
-- Wires the capture + ghost-text lifecycle onto codediff's User autocmds:
--   - CodeDiffRender -> register the note keymaps on the (real) modified
--                       buffer AND (re)draw ghost text for the rendered file
--                       from the store, re-anchoring each note's snippet.
--   - CodeDiffClose  -> remove this tabpage's ghost extmarks + keymaps.
--
-- Why CodeDiffRender and not CodeDiffOpen: at CodeDiffOpen the session's
-- modified buffer is still a short-lived placeholder ("CodeDiff N.M"); codediff
-- then asynchronously swaps in the real working-file buffer. A keymap set at
-- open lands on the placeholder and is lost on the swap. CodeDiffRender fires
-- once the real buffer is in place (verified: session.modified.bufnr is the
-- working file there), so both the keymap and ghost text must anchor to it.
--
-- The store (spec 01) is the single source of truth. Everything here is
-- display/capture glue; nothing persists except through store.add/update.

local actions = require("codediff_review.actions")
local capture = require("codediff_review.capture")
local ghost = require("codediff_review.ghost")
local peek = require("codediff_review.peek")
local repo = require("codediff_review.repo")
local store_api = require("codediff_review.store")
local ui = require("codediff_review.ui")

local M = {}

-- The modified buffer each diff tabpage is currently showing, i.e. the one that
-- carries our keymaps and ghost text: attached[tabpage] = <bufnr>
local attached = {}

local function api()
    return require("codediff.api")
end

-- The diff session showing a buffer. Looked up by buffer, not current tabpage:
-- the real file may also be open in an ordinary tab, where the map works too.
local function session_showing(bufnr)
    for tabpage, shown in pairs(attached) do
        if shown == bufnr then
            return api().get_session(tabpage)
        end
    end
end

local function cursor_line()
    return vim.api.nvim_win_get_cursor(0)[1]
end

local function capture_selection(bufnr)
    -- Leave visual mode so the '< / '> marks are set before we read them.
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc>", true, false, true), "x", false)
    capture.capture(session_showing(bufnr), capture.visual_range(), M.refresh)
end

local function edit_or_capture_line(bufnr)
    local line = cursor_line()
    local id, range = ghost.note_at(bufnr, line)
    if id then
        actions.edit(repo.git_root(vim.api.nvim_buf_get_name(bufnr)), id, range)
    else
        capture.capture(session_showing(bufnr), { start = line, ["end"] = line }, M.refresh)
    end
end

local function delete_note(bufnr)
    local id = ghost.note_at(bufnr, cursor_line())
    if id then
        actions.delete(repo.git_root(vim.api.nvim_buf_get_name(bufnr)), id)
    else
        ui.warn("No note on this line.")
    end
end

local function peek_note(bufnr)
    local id, range = ghost.note_at(bufnr, cursor_line())
    if id then
        peek.open(repo.git_root(vim.api.nvim_buf_get_name(bufnr)), id, range, ghost.ordinal(bufnr, id))
    else
        ui.warn("No note on this line.")
    end
end

local function goto_note(bufnr, forward)
    local line = ghost.adjacent_line(bufnr, cursor_line(), forward)
    if line then
        vim.cmd("normal! m'") -- so <C-o> returns
        vim.api.nvim_win_set_cursor(0, { line, 0 })
        peek.close() -- with a single note, peeking again would enter the float
        peek_note(bufnr)
    else
        ui.warn("No notes in this file.")
    end
end

-- Buffer-local maps for the modified buffer only. codediff's set_keymap maps
-- BOTH sides, but notes are modified-side-only.
local KEYMAPS = {
    { "x", "<leader>gn", capture_selection, "Review: note on selection" },
    { "n", "<leader>gn", edit_or_capture_line, "Review: add or edit note on this line" },
    { "n", "<leader>gk", peek_note, "Review: read note on this line" },
    { "n", "<leader>gx", delete_note, "Review: delete note on this line" },
    {
        "n",
        "]n",
        function(bufnr)
            goto_note(bufnr, true)
        end,
        "Review: next note",
    },
    {
        "n",
        "[n",
        function(bufnr)
            goto_note(bufnr, false)
        end,
        "Review: previous note",
    },
}

-- Idempotent: codediff re-fires CodeDiffRender on navigation/reopen, and a
-- buffer-local set simply overwrites.
local function set_keymaps(bufnr)
    for _, map in ipairs(KEYMAPS) do
        local mode, lhs, action, desc = unpack(map)
        vim.keymap.set(mode, lhs, function()
            action(bufnr)
        end, { buffer = bufnr, silent = true, desc = desc })
    end
end

-- Remove our keymaps and ghost text from the buffer a tabpage was showing,
-- unless another diff tabpage still shows the same buffer.
local function detach(tabpage)
    local bufnr = attached[tabpage]
    attached[tabpage] = nil
    if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) or vim.tbl_contains(vim.tbl_values(attached), bufnr) then
        return
    end
    ghost.clear(bufnr)
    for _, map in ipairs(KEYMAPS) do
        pcall(vim.keymap.del, map[1], map[2], { buffer = bufnr })
    end
end

local function attach(tabpage, bufnr)
    if attached[tabpage] ~= bufnr then
        detach(tabpage)
    end
    if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
        attached[tabpage] = bufnr
        set_keymaps(bufnr)
    end
end

--- Render ghost text for a single file in a session's modified buffer, from the
--- store. Safe to call repeatedly; it clears and redraws every time.
--- @param session table codediff session snapshot
--- @param file string|nil repo-relative file path (defaults to session.modified.path)
function M.render_file(session, file)
    if not session or not session.modified then
        return
    end
    local bufnr = session.modified.bufnr
    file = file or session.modified.path
    if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) or not file or file == "" then
        return
    end

    local store = repo.current_store(vim.api.nvim_buf_get_name(bufnr))
    if not store then
        return
    end

    ghost.render(store, store_api, bufnr, file)
end

local function refresh_open_sessions()
    local ok, codediff = pcall(api)
    if not ok then
        return
    end
    for _, tabpage in ipairs(vim.api.nvim_list_tabpages()) do
        local session = codediff.get_session(tabpage)
        if session then
            M.render_file(session)
        end
    end
end

--- Redraw everything on screen that shows notes: ghost text in open diffs and
--- open review buffers. Call after any store change made outside a render.
function M.refresh()
    peek.close() -- its note may have changed or be gone
    refresh_open_sessions()
    require("codediff_review.review_buffer").refresh()
end

--- Query the anchored / orphaned split for a repo-relative file in a session.
--- Exposed for spec 03's list UI: it re-searches the live buffer so orphaned
--- classification is always current, with no persisted flag to trust.
--- @param session table codediff session snapshot
--- @param file string repo-relative path
--- @return table { anchored = {...}, orphaned = {...} }
function M.classify_file(session, file)
    local bufnr = session and session.modified and session.modified.bufnr
    if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
        return { anchored = {}, orphaned = {} }
    end
    local store = repo.current_store(vim.api.nvim_buf_get_name(bufnr))
    if not store then
        return { anchored = {}, orphaned = {} }
    end
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    return require("codediff_review.anchor").classify(store, store_api, file, lines)
end

local function on_render(ev)
    local session = api().get_session(ev.data.tabpage)
    if not session then
        return
    end
    -- The real working-file buffer is live now; anchor the note keymaps to it...
    attach(ev.data.tabpage, session.modified and session.modified.bufnr)
    -- ...and (re)draw ghost text for the file just rendered.
    M.render_file(session, ev.data.path)
end

local function on_close(ev)
    detach(ev.data.tabpage)
end

-- Guard so re-running setup (lazy reload, :source) does not stack autocmds.
local did_setup = false

--- Wire the annotation lifecycle. Call once from the plugin spec's config.
function M.setup()
    if did_setup then
        return
    end
    did_setup = true

    local group = vim.api.nvim_create_augroup("CodeDiffReviewAnnotations", { clear = true })
    vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "CodeDiffRender",
        callback = on_render,
    })
    vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "CodeDiffClose",
        callback = on_close,
    })
    vim.api.nvim_create_autocmd("ColorScheme", {
        group = group,
        callback = ui.ensure_highlights,
    })
    -- The inline note text is cut to the width of its window.
    vim.api.nvim_create_autocmd("WinResized", {
        group = group,
        callback = function()
            for _, win in ipairs(vim.v.event.windows) do
                local shown = vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win)
                if shown and vim.tbl_contains(vim.tbl_values(attached), shown) then
                    refresh_open_sessions()
                    return
                end
            end
        end,
    })
end

return M

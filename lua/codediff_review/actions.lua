-- What you can do to one existing note, shared by the diff view, the review
-- buffer and the Telescope picker.

local editor = require("codediff_review.editor")
local sending = require("codediff_review.sending")
local store_api = require("codediff_review.store")
local ui = require("codediff_review.ui")

local M = {}

-- Required lazily: the annotation runtime requires this module.
local function refresh()
    require("codediff_review").refresh()
end

--- Open the editor float on a note.
--- @param root string absolute repo root
--- @param id string note id
--- @param range table|nil the note's lines in the current window, to open next to
function M.edit(root, id, range)
    if sending.is_sending(root, id) then
        ui.warn("This note is being sent. Edit it once that finishes.")
        return
    end
    local note = store_api.get(store_api.load(root), id)
    if not note then
        ui.warn("This note no longer exists.")
        return
    end
    editor.open({
        title = editor.location_title("Edit note", note.file, note.range),
        range = range,
        text = note.text,
        on_save = function(text)
            store_api.update(store_api.load(root), id, { text = text })
            refresh()
        end,
    })
end

--- Delete a note after confirmation.
--- @param root string absolute repo root
--- @param id string note id
function M.delete(root, id)
    local note = store_api.get(store_api.load(root), id)
    if not note then
        ui.warn("This note no longer exists.")
        return
    end
    vim.ui.select({ "Yes", "No" }, { prompt = ('Delete note "%s"?'):format(ui.summary(note.text)) }, function(choice)
        if choice == "Yes" then
            store_api.delete(store_api.load(root), id)
            refresh()
        end
    end)
end

-- Show the note in an open diff of this repo, switching the diff to its file.
-- History diffs are skipped: they show other versions of the file.
local function jump_in_diff(root, note)
    local ok, codediff = pcall(require, "codediff.api")
    if not ok then
        return false
    end
    for _, tabpage in ipairs(vim.api.nvim_list_tabpages()) do
        local session = codediff.get_session(tabpage)
        if session and session.git_root == root and session.mode ~= "history" then
            if codediff.jump_to({ path = note.file, line = note.range.start, tabpage = tabpage }) then
                vim.api.nvim_set_current_tabpage(tabpage)
                return true
            end
        end
    end
    return false
end

local function in_diff_tab()
    local ok, codediff = pcall(require, "codediff.api")
    return ok and codediff.get_session(vim.api.nvim_get_current_tabpage()) ~= nil
end

--- Go to a note's code: in an open diff when one shows the file, else the file
--- itself (in a new tab rather than on top of a diff).
--- @param root string absolute repo root
--- @param note table note record
function M.jump(root, note)
    if jump_in_diff(root, note) then
        return
    end
    local path = root .. "/" .. note.file
    if vim.fn.filereadable(path) == 0 then
        ui.warn(note.file .. " no longer exists.")
        return
    end
    local open = "edit "
    if in_diff_tab() then
        open = "tabedit "
    elseif vim.bo.filetype == "codediff-review" then
        vim.cmd("wincmd p")
    end
    vim.cmd(open .. vim.fn.fnameescape(path))
    vim.api.nvim_win_set_cursor(0, { math.min(note.range.start, vim.api.nvim_buf_line_count(0)), 0 })
end

return M

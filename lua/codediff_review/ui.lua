-- Shared presentation: notifications, and how a note's state looks everywhere
-- (diff markers, review buffer, quickfix, Telescope).

local sending = require("codediff_review.sending")
local store_api = require("codediff_review.store")

local M = {}

function M.notify(msg, level)
    vim.notify(msg, level or vim.log.levels.INFO, { title = "CodeDiff Review" })
end

function M.warn(msg)
    M.notify(msg, vim.log.levels.WARN)
end

M.STATES = {
    draft = { icon = "󰆉", label = "draft", hl = "CodeDiffReviewGhost" },
    sending = { icon = "󰔟", label = "sending", hl = "CodeDiffReviewGhostSending" },
    sent = { icon = "󰍡", label = "sent", hl = "CodeDiffReviewGhostSubmitted" },
    orphaned = { icon = "󰀦", label = "orphaned", hl = "CodeDiffReviewOrphan" },
}

--- The state to show for a note. A sent note stays "sent" even when its code is
--- gone: that is the expected outcome of Claude acting on it.
--- @param root string absolute repo root
--- @param note table note record
--- @param orphaned boolean|nil
--- @return table one of M.STATES
function M.state_of(root, note, orphaned)
    if sending.is_sending(root, note.id) then
        return M.STATES.sending
    end
    if note.status == store_api.STATUS.SUBMITTED then
        return M.STATES.sent
    end
    return orphaned and M.STATES.orphaned or M.STATES.draft
end

--- First line of a note body.
--- @param text string|nil
--- @return string
function M.first_line(text)
    return (vim.split(text or "", "\n", { plain = true })[1])
end

local SUMMARY_CHARS = 60

--- One-line version of a note body: "Handle the nil case… (+2 lines)".
--- @param text string|nil
--- @return string
function M.summary(text)
    local line = M.first_line(text)
    if vim.fn.strchars(line) > SUMMARY_CHARS then
        line = vim.fn.strcharpart(line, 0, SUMMARY_CHARS - 1) .. "…"
    end
    local _, more = (text or ""):gsub("\n", "")
    if more > 0 then
        line = ("%s (+%d %s)"):format(line, more, more == 1 and "line" or "lines")
    end
    return line
end

--- "L10–12", or "L10" for a single line.
--- @param range table { start, ["end"] } (1-based)
--- @return string
function M.range_label(range)
    if range.start == range["end"] then
        return ("L%d"):format(range.start)
    end
    return ("L%d–%d"):format(range.start, range["end"])
end

--- Link our highlight groups to stock ones. default=true lets a colorscheme or
--- user override win.
function M.ensure_highlights()
    local links = {
        CodeDiffReviewGhost = "DiagnosticInfo",
        CodeDiffReviewGhostSending = "DiagnosticHint",
        CodeDiffReviewGhostSubmitted = "Comment",
        CodeDiffReviewOrphan = "DiagnosticWarn",
        CodeDiffReviewTitle = "Title",
        CodeDiffReviewHelp = "Comment",
        CodeDiffReviewKey = "Special",
        CodeDiffReviewFile = "Directory",
        CodeDiffReviewRange = "Number",
        CodeDiffReviewSnippet = "Comment",
    }
    for group, target in pairs(links) do
        vim.api.nvim_set_hl(0, group, { link = target, default = true })
    end
end

return M

-- Peek: a read-only float with a note's full text, for notes whose end-of-line
-- text is cut off. Closes on the next cursor move; opening it again enters it.

local store_api = require("codediff_review.store")
local ui = require("codediff_review.ui")

local M = {}

--- @param root string absolute repo root
--- @param id string note id
function M.open(root, id)
    local note = store_api.get(store_api.load(root), id)
    if not note then
        ui.warn("This note no longer exists.")
        return
    end
    ui.ensure_highlights()
    local state = ui.state_of(root, note)
    local _, win = vim.lsp.util.open_floating_preview(vim.split(note.text, "\n", { plain = true }), "markdown", {
        border = "rounded",
        max_width = 72,
        max_height = 16,
        wrap = true,
        focus_id = "codediff-review-peek",
        title = {
            { (" %s %s "):format(state.icon, state.label), state.hl },
            { ui.range_label(note.range) .. " ", "CodeDiffReviewHelp" },
        },
        title_pos = "left",
    })
    vim.wo[win].winhighlight = "FloatBorder:" .. state.hl
    vim.wo[win].spell = false
end

return M

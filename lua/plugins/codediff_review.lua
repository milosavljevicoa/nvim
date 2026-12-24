-- Review annotations: manual-purge commands/keymaps under the <leader>g group.
--
-- This is a local (non-plugin) spec: it ships no remote repo, it just wires the
-- note-store's purge operations into keymaps and :commands. The rich review UI
-- is spec 03; this keeps the surface minimal.

local function notify(msg, level)
    require("codediff_review.ui").notify(msg, level)
end

local function with_store(action)
    local repo = require("codediff_review.repo")
    local store = repo.current_store()
    if not store then
        notify("Not inside a git repository.", vim.log.levels.WARN)
        return
    end
    action(store)
end

local function refresh_views()
    require("codediff_review").refresh()
end

local function purge_submitted()
    with_store(function(store)
        local removed = require("codediff_review.store").purge_submitted(store)
        refresh_views()
        notify(("Cleared %s."):format(require("codediff_review.ui").plural(removed, "sent note")))
    end)
end

local function purge_all()
    with_store(function(store)
        vim.ui.select({ "Yes", "No" }, { prompt = "Delete ALL review notes for this repo?" }, function(choice)
            if choice ~= "Yes" then
                return
            end
            local removed = require("codediff_review.store").purge_all(store)
            refresh_views()
            notify(("Deleted %s."):format(require("codediff_review.ui").plural(removed, "note")))
        end)
    end)
end

-- Spec 03 collection + submit surfaces. Each resolves the current repo itself so
-- it works from a diff buffer or any file inside the repo.
local function with_repo(action)
    local repo = require("codediff_review.repo")
    local root = repo.git_root()
    if not root then
        notify("Not inside a git repository.", vim.log.levels.WARN)
        return
    end
    action(root)
end

local function populate_quickfix()
    with_repo(function(root)
        local count = require("codediff_review.collect").populate_quickfix(root)
        if count == 0 then
            notify("No review notes to list.", vim.log.levels.WARN)
            return
        end
        vim.cmd("botright copen")
    end)
end

local function pick_notes()
    with_repo(function(root)
        local store = require("codediff_review.store").load(root)
        local entries = require("codediff_review.collect").collect(store)
        if #entries == 0 then
            notify("No review notes to pick.", vim.log.levels.WARN)
            return
        end
        require("codediff_review.pickers").notes_picker(entries, root)
    end)
end

local function open_review_buffer()
    with_repo(function(root)
        require("codediff_review.review_buffer").open(root)
    end)
end

return {
    dir = vim.fn.stdpath("config") .. "/lua/codediff_review",
    name = "codediff-review",
    -- Load at startup (after UI): the capture keymap is a buffer-local map that
    -- the CodeDiffOpen autocmd (wired in config -> setup) installs on each diff.
    -- That autocmd must exist BEFORE the first :CodeDiff, so we can't rely on the
    -- `keys` below to lazy-load us -- <leader>gn isn't among them and codediff
    -- loads independently. VeryLazy is cheap here: setup() doesn't touch
    -- codediff.api until a diff is actually opened.
    event = "VeryLazy",
    keys = {
        { "<leader>gP", purge_submitted, desc = "Review: clear sent notes" },
        { "<leader>gX", purge_all, desc = "Review: delete ALL notes" },
        { "<leader>gl", populate_quickfix, desc = "Review: list notes (quickfix)" },
        { "<leader>gf", pick_notes, desc = "Review: find notes (Telescope)" },
        { "<leader>gr", open_review_buffer, desc = "Review: open review (read, send)" },
    },
    config = function()
        -- Spec 02: capture + ghost-text annotation lifecycle on codediff views.
        require("codediff_review").setup()

        vim.api.nvim_create_user_command("CodeDiffReviewPurgeSubmitted", purge_submitted, {
            desc = "Purge submitted review notes for the current repo",
        })
        vim.api.nvim_create_user_command("CodeDiffReviewPurgeAll", purge_all, {
            desc = "Purge all review notes for the current repo",
        })
        vim.api.nvim_create_user_command("CodeDiffReviewDeleteNote", function(cmd)
            with_store(function(store)
                local ok = require("codediff_review.store").delete(store, cmd.args)
                if ok then
                    refresh_views()
                    notify("Deleted note " .. cmd.args)
                else
                    notify("No such note: " .. cmd.args, vim.log.levels.WARN)
                end
            end)
        end, {
            nargs = 1,
            desc = "Delete a single review note by id",
        })

        vim.api.nvim_create_user_command("CodeDiffReviewList", populate_quickfix, {
            desc = "List review notes in the quickfix list",
        })
        vim.api.nvim_create_user_command("CodeDiffReviewPick", pick_notes, {
            desc = "Pick a review note with Telescope",
        })
        vim.api.nvim_create_user_command("CodeDiffReviewSubmit", open_review_buffer, {
            desc = "Open the review/submit buffer",
        })
    end,
}

-- Notes for Claude: the repo-wide keymaps under <leader>n and their :commands. A
-- local spec with no remote repo; the module lives in lua/claude_notes.

local function notify(msg, level)
    require("claude_notes.ui").notify(msg, level)
end

local function with_repo(action)
    local root = require("claude_notes.repo").git_root()
    if not root then
        notify("Not inside a git repository.", vim.log.levels.WARN)
        return
    end
    action(root)
end

local function with_store(action)
    with_repo(function(root)
        action(require("claude_notes.store").load(root))
    end)
end

local function refresh_views()
    require("claude_notes").refresh()
end

local function purge_submitted()
    with_store(function(store)
        local removed = require("claude_notes.store").purge_submitted(store)
        refresh_views()
        notify(("Cleared %s."):format(require("claude_notes.ui").plural(removed, "sent note")))
    end)
end

local function purge_all()
    with_repo(function(root)
        local ui = require("claude_notes.ui")
        ui.confirm("Delete ALL notes for this repo?", function()
            local store_api = require("claude_notes.store")
            local removed = store_api.purge_all(store_api.load(root))
            refresh_views()
            notify(("Deleted %s."):format(ui.plural(removed, "note")))
        end)
    end)
end

local function populate_quickfix()
    with_repo(function(root)
        local count = require("claude_notes.collect").populate_quickfix(root)
        if count == 0 then
            notify("No notes to list.", vim.log.levels.WARN)
            return
        end
        vim.cmd("Trouble qflist open")
    end)
end

local function pick_notes()
    with_repo(function(root)
        local store = require("claude_notes.store").load(root)
        local entries = require("claude_notes.collect").collect(store)
        if #entries == 0 then
            notify("No notes to pick.", vim.log.levels.WARN)
            return
        end
        require("claude_notes.pickers").notes_picker(entries, root)
    end)
end

local function open_notes_buffer()
    with_repo(function(root)
        require("claude_notes.notes_buffer").open(root)
    end)
end

return {
    dir = vim.fn.stdpath("config") .. "/lua/claude_notes",
    name = "claude-notes",
    -- Load at startup (after UI): <leader>nn and the other per-note maps are
    -- buffer-local, installed by autocmds (wired in config -> setup) on each file
    -- and diff. Those must exist BEFORE the first :CodeDiff, so we can't rely on
    -- the `keys` below to lazy-load us. VeryLazy is cheap here: setup() doesn't
    -- touch codediff.api until a diff is actually opened.
    event = "VeryLazy",
    keys = {
        { "<leader>nP", purge_submitted, desc = "Notes: clear sent notes" },
        { "<leader>nX", purge_all, desc = "Notes: delete ALL notes" },
        { "<leader>nl", populate_quickfix, desc = "Notes: list notes (quickfix)" },
        { "<leader>nf", pick_notes, desc = "Notes: find notes (Telescope)" },
        { "<leader>nr", open_notes_buffer, desc = "Notes: open notes (read, send)" },
    },
    config = function()
        -- Capture + ghost-text annotation lifecycle on files and codediff views.
        require("claude_notes").setup()

        vim.api.nvim_create_user_command("ClaudeNotesPurgeSubmitted", purge_submitted, {
            desc = "Purge submitted notes for the current repo",
        })
        vim.api.nvim_create_user_command("ClaudeNotesPurgeAll", purge_all, {
            desc = "Purge all notes for the current repo",
        })
        vim.api.nvim_create_user_command("ClaudeNotesDeleteNote", function(cmd)
            with_store(function(store)
                local ok = require("claude_notes.store").delete(store, cmd.args)
                if ok then
                    refresh_views()
                    notify("Deleted note " .. cmd.args)
                else
                    notify("No such note: " .. cmd.args, vim.log.levels.WARN)
                end
            end)
        end, {
            nargs = 1,
            desc = "Delete a single note by id",
        })

        vim.api.nvim_create_user_command("ClaudeNotesList", populate_quickfix, {
            desc = "List notes in the quickfix list",
        })
        vim.api.nvim_create_user_command("ClaudeNotesPick", pick_notes, {
            desc = "Pick a note with Telescope",
        })
        vim.api.nvim_create_user_command("ClaudeNotesOpen", open_notes_buffer, {
            desc = "Open the notes buffer",
        })
    end,
}

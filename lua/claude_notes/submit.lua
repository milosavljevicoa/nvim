-- Submit orchestration: assemble the document from the batch of
-- draft notes and push it to one chosen running Claude session via herdr, with a
-- fallback the user picks when no session can take it.
--
-- Flow:
--   1. The caller supplies the draft notes (orphaned notes are EXCLUDED — their
--      snippet no longer exists so the @path#L.. mention would be stale; the user
--      still sees them in the notes buffer). Notes already being sent are skipped.
--   2. Build the markdown doc (doc.lua, pure).
--   3. herdr sessions rooted at this repo: 1 => auto, >1 => picker, 0 (or no
--      herdr) => ask before starting a fresh Claude or writing a file.
--   4. While Claude works the notes are "sending". On completion they flip to
--      `submitted`; on failure they are plain drafts again. Never parse Claude's
--      reply.

local doc = require("claude_notes.doc")
local herdr = require("claude_notes.herdr")
local handoff = require("claude_notes.handoff")
local pickers = require("claude_notes.pickers")
local sending = require("claude_notes.sending")
local store_api = require("claude_notes.store")
local ui = require("claude_notes.ui")

local M = {}

local COMPLETION_HINT = "Claude finished — re-run `<leader>gc` to review the changes."

-- Required lazily: the notes buffer, which this redraws, requires this module.
local function refresh()
    require("claude_notes").refresh()
end

local function mark_batch_submitted(root, note_ids)
    local store = store_api.load(root)
    for _, id in ipairs(note_ids) do
        if store_api.get(store, id) then
            store_api.mark_submitted(store, id)
        end
    end
end

local function note_ids(notes)
    local ids = {}
    for _, note in ipairs(notes) do
        ids[#ids + 1] = note.id
    end
    return ids
end

local function report_failure(label, stderr)
    local code = herdr.error_code(stderr)
    local hint = ""
    if code == "agent_blocked" then
        hint = "\nThat Claude session is waiting for an answer. Reply to it, then submit again."
    elseif code == "agent_prompt_stalled" then
        hint = "\nThe notes may still have arrived. Check that session before submitting again."
    end
    local detail = (stderr or "") ~= "" and ("\n" .. stderr) or ""
    ui.notify(("Sending the notes via %s failed; they were left as draft.%s%s"):format(label, hint, detail), vim.log.levels.ERROR)
end

-- Run `dispatch(on_done)` with the batch marked as sending until it completes.
local function send(root, notes, label, dispatch)
    local ids = note_ids(notes)

    -- Started after dispatch, so a failure to spawn leaves nothing marked. The
    -- callback is always scheduled, so it cannot run before this returns.
    dispatch(function(ok, stderr)
        sending.finish(root, ids)
        if ok then
            mark_batch_submitted(root, ids)
            ui.notify(COMPLETION_HINT)
        elseif herdr.error_code(stderr) == "timeout" then
            -- Only our wait ran out: the notes were delivered.
            mark_batch_submitted(root, ids)
            ui.notify("Notes sent, but Claude is still working on them. Check that session for progress.")
        else
            report_failure(label, stderr)
        end
        refresh()
    end)
    sending.start(root, ids)
    refresh()
end

local function dispatch_to_agent(root, agent, document, notes)
    send(root, notes, "herdr", function(on_done)
        herdr.dispatch(agent.pane_id, document, on_done)
    end)
    ui.notify(("Sending %s to %s…"):format(ui.plural(#notes, "note"), agent.terminal_title_stripped or agent.pane_id))
end

local function run_claude(root, document, notes)
    send(root, notes, "claude -p", function(on_done)
        handoff.run_claude(root, document, on_done)
    end)
    ui.notify(("Running `claude -p` for %s…"):format(ui.plural(#notes, "note")))
end

local function write_to_file(root, document)
    local path = handoff.write_doc(root, document)
    ui.notify(("Notes written to:\n%s\nPaste that file into a Claude session. The notes stay drafts."):format(path))
end

-- No session can take the notes. Never start a fresh Claude unasked: it is not
-- the session that wrote the code.
local function offer_fallback(root, reason, document, notes)
    local choices = {
        { label = "Write the notes to a file", run = write_to_file },
        { label = "Cancel", run = function() end },
    }
    if handoff.claude_available() then
        table.insert(choices, 1, { label = "Start a fresh Claude (claude -p)", run = run_claude })
    end
    vim.ui.select(choices, {
        prompt = reason .. " Send the notes how?",
        format_item = function(choice)
            return choice.label
        end,
    }, function(choice)
        if choice then
            choice.run(root, document, notes)
        end
    end)
end

local function dispatch_via_herdr(root, document, notes)
    local sessions = herdr.sessions_for_repo(root)

    if #sessions == 0 then
        offer_fallback(root, "No running Claude session in this repo.", document, notes)
        return
    end
    if #sessions == 1 then
        dispatch_to_agent(root, sessions[1], document, notes)
        return
    end
    pickers.session_picker(sessions, function(agent)
        dispatch_to_agent(root, agent, document, notes)
    end)
end

--- Submit a batch of draft notes. The caller supplies the notes already chosen
--- (e.g. the draft notes shown in the notes buffer, orphaned excluded). No-op
--- with a notice when the batch is empty.
--- @param root string absolute repo root
--- @param notes table[] note records to include in the doc + flip on success
function M.submit(root, notes)
    if #notes == 0 then
        ui.warn("No draft notes to submit (orphaned notes are not sent).")
        return
    end
    notes = vim.tbl_filter(function(note)
        return not sending.is_sending(root, note.id)
    end, notes)
    if #notes == 0 then
        ui.warn("These notes are already being sent.")
        return
    end

    local document = doc.build(notes)

    if herdr.available() then
        dispatch_via_herdr(root, document, notes)
        return
    end
    offer_fallback(root, "herdr is not installed.", document, notes)
end

return M

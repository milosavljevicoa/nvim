-- Submit orchestration (spec 03): assemble the review doc from the batch of
-- draft notes and push it to one chosen running Claude session via herdr, with a
-- fallback the user picks when no session can take it.
--
-- Flow:
--   1. The caller supplies the draft notes (orphaned notes are EXCLUDED — their
--      snippet no longer exists so the @path#L.. mention would be stale; the user
--      still sees them in the review buffer). Notes already being sent are skipped.
--   2. Build the markdown doc (doc.lua, pure).
--   3. herdr sessions rooted at this repo: 1 => auto, >1 => picker, 0 (or no
--      herdr) => ask before starting a fresh Claude or writing a file.
--   4. While Claude works the notes are "sending". On completion they flip to
--      `submitted`; on failure they are plain drafts again. Never parse Claude's
--      reply.

local doc = require("codediff_review.doc")
local herdr = require("codediff_review.herdr")
local handoff = require("codediff_review.handoff")
local pickers = require("codediff_review.pickers")
local sending = require("codediff_review.sending")
local store_api = require("codediff_review.store")
local ui = require("codediff_review.ui")

local M = {}

local COMPLETION_HINT = "Claude finished — re-run `<leader>gc` to review the changes."

-- Required lazily: the review buffer, which this redraws, requires this module.
local function refresh()
    require("codediff_review").refresh()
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
        hint = "\nThe review may still have arrived. Check that session before submitting again."
    end
    local detail = (stderr or "") ~= "" and ("\n" .. stderr) or ""
    ui.notify(("Sending the review via %s failed; notes left as draft.%s%s"):format(label, hint, detail), vim.log.levels.ERROR)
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
            -- Only our wait ran out: the review was delivered.
            mark_batch_submitted(root, ids)
            ui.notify("Review sent, but Claude is still working on it. Check that session for progress.")
        else
            report_failure(label, stderr)
        end
        refresh()
    end)
    sending.start(root, ids)
    refresh()
end

local function dispatch_to_agent(root, agent, review_doc, notes)
    send(root, notes, "herdr", function(on_done)
        herdr.dispatch(agent.pane_id, review_doc, on_done)
    end)
    ui.notify(("Sending %d note(s) to %s…"):format(#notes, agent.terminal_title_stripped or agent.pane_id))
end

local function run_claude(root, review_doc, notes)
    send(root, notes, "claude -p", function(on_done)
        handoff.run_claude(root, review_doc, on_done)
    end)
    ui.notify(("Running `claude -p` for %d note(s)…"):format(#notes))
end

local function write_to_file(root, review_doc)
    local path = handoff.write_doc(root, review_doc)
    ui.notify(("Review written to:\n%s\nPaste it into a Claude session. Notes left as draft."):format(path))
end

-- No session can take the review. Never start a fresh Claude unasked: it is not
-- the session that wrote the code.
local function offer_fallback(root, reason, review_doc, notes)
    local choices = {
        { label = "Write the review to a file", run = write_to_file },
        { label = "Cancel", run = function() end },
    }
    if handoff.claude_available() then
        table.insert(choices, 1, { label = "Start a fresh Claude (claude -p)", run = run_claude })
    end
    vim.ui.select(choices, {
        prompt = reason .. " Send the review how?",
        format_item = function(choice)
            return choice.label
        end,
    }, function(choice)
        if choice then
            choice.run(root, review_doc, notes)
        end
    end)
end

local function dispatch_via_herdr(root, review_doc, notes)
    local sessions = herdr.sessions_for_repo(root)

    if #sessions == 0 then
        offer_fallback(root, "No running Claude session in this repo.", review_doc, notes)
        return
    end
    if #sessions == 1 then
        dispatch_to_agent(root, sessions[1], review_doc, notes)
        return
    end
    pickers.session_picker(sessions, function(agent)
        dispatch_to_agent(root, agent, review_doc, notes)
    end)
end

--- Submit a batch of draft notes. The caller supplies the notes already chosen
--- (e.g. the draft notes shown in the review buffer, orphaned excluded). No-op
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

    local review_doc = doc.build(notes)

    if herdr.available() then
        dispatch_via_herdr(root, review_doc, notes)
        return
    end
    offer_fallback(root, "herdr is not installed.", review_doc, notes)
end

return M

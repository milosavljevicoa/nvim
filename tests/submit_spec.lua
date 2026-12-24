-- Submit flow with a stubbed transport: nothing here reaches a real session.

local handoff = require("codediff_review.handoff")
local herdr = require("codediff_review.herdr")
local review_buffer = require("codediff_review.review_buffer")
local store = require("codediff_review.store")

package.loaded["codediff.api"] = package.loaded["codediff.api"] or { get_session = function() end }

local function press(keys)
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "xm", false)
end

local function screen()
    return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
end

describe("codediff_review submit", function()
    local root, note, sessions, dispatched, claude_runs, offered, choose
    local real = {
        available = herdr.available,
        sessions_for_repo = herdr.sessions_for_repo,
        dispatch = herdr.dispatch,
        claude_available = handoff.claude_available,
        run_claude = handoff.run_claude,
        select = vim.ui.select,
        notify = vim.notify,
    }

    local function status()
        return store.get(store.load(root), note.id).status
    end

    before_each(function()
        vim.cmd("silent! only!")
        root = vim.fn.tempname()
        vim.fn.mkdir(root, "p")
        vim.fn.writefile({ "alpha" }, root .. "/a.lua")
        store.set_base_dir(vim.fn.tempname())
        note = store.add(store.load(root), {
            file = "a.lua",
            range = { start = 1, ["end"] = 1 },
            snippet = "alpha",
            text = "why?",
        })

        sessions, dispatched, claude_runs, offered, choose = { { pane_id = "p1" } }, {}, 0, nil, nil
        vim.notify = function() end
        herdr.available = function()
            return true
        end
        herdr.sessions_for_repo = function()
            return sessions
        end
        herdr.dispatch = function(_, doc, on_done)
            dispatched[#dispatched + 1] = { doc = doc, done = on_done }
        end
        handoff.claude_available = function()
            return true
        end
        handoff.run_claude = function()
            claude_runs = claude_runs + 1
        end
        vim.ui.select = function(items, _, on_choice)
            offered = items
            on_choice(choose and items[choose])
        end
        review_buffer.open(root)
    end)

    after_each(function()
        for _, d in ipairs(dispatched) do
            d.done(false, "")
        end
        herdr.available = real.available
        herdr.sessions_for_repo = real.sessions_for_repo
        herdr.dispatch = real.dispatch
        handoff.claude_available = real.claude_available
        handoff.run_claude = real.run_claude
        vim.ui.select = real.select
        vim.notify = real.notify
    end)

    it("sends once however often s is pressed, then marks the note sent", function()
        press("s")
        press("s")
        assert.are.equal(1, #dispatched)
        assert.are.equal("draft", status())
        assert.is_truthy(screen():find("sending…", 1, true))

        dispatched[1].done(true, "")
        assert.are.equal("submitted", status())
        assert.is_truthy(screen():find("1 note already sent", 1, true))
        dispatched = {}
    end)

    it("does not open the editor for a note being sent", function()
        press("s")
        vim.fn.search("why?")
        press("e")
        assert.are.equal("", vim.api.nvim_win_get_config(0).relative)
    end)

    it("returns the note to draft after a failure, so it can be sent again", function()
        press("s")
        dispatched[1].done(false, '{"error":{"code":"agent_blocked","message":"x"}}')
        assert.are.equal("draft", status())
        assert.is_nil(screen():find("sending…", 1, true))
        press("s")
        assert.are.equal(2, #dispatched)
    end)

    it("treats a wait timeout as sent", function()
        press("s")
        dispatched[1].done(false, '{"error":{"code":"timeout","message":"x"},"id":"cli:agent:prompt"}')
        assert.are.equal("submitted", status())
        dispatched = {}
    end)

    it("never starts claude -p unless it is chosen", function()
        sessions = {}
        press("s")
        assert.are.equal(3, #offered)
        assert.are.equal(0, claude_runs)
        choose = 1
        press("s")
        assert.are.equal(1, claude_runs)
    end)

    it("does not send a note whose code is gone from an unopened file", function()
        vim.fn.writefile({ "rewritten" }, root .. "/a.lua")
        press("s")
        assert.are.equal(0, #dispatched)
    end)

    it("waits for both states herdr uses for a finished agent", function()
        local real_system, argv = vim.system, nil
        vim.system = function(cmd)
            argv = table.concat(cmd, " ")
        end
        real.dispatch("p1", "doc", function() end)
        vim.system = real_system
        assert.is_truthy(argv:find("--until idle --until done", 1, true))
    end)
end)

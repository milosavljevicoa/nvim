-- Diff lifecycle + review buffer against a real temp git repo and a stubbed
-- codediff.api: markers and the capture keymap must follow the store and the
-- file on screen, and leave nothing behind.

local store = require("codediff_review.store")

local sessions = {}
package.loaded["codediff.api"] = {
    get_session = function(tabpage)
        return sessions[tabpage]
    end,
}

local review = require("codediff_review")
local ghost = require("codediff_review.ghost")
local review_buffer = require("codediff_review.review_buffer")

local function markers(bufnr)
    local count = 0
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ghost.NS, 0, -1, { details = true })) do
        if mark[4].virt_text then
            count = count + 1
        end
    end
    return count
end

local function has_capture_map(bufnr)
    for _, map in ipairs(vim.api.nvim_buf_get_keymap(bufnr, "x")) do
        if map.desc == "Review: note on selection" then
            return true
        end
    end
    return false
end

local function press(keys)
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "xm", false)
end

describe("codediff_review lifecycle", function()
    local root, tab

    local function buffer_for(file)
        vim.fn.writefile({ "alpha", "beta" }, root .. "/" .. file)
        local bufnr = vim.fn.bufadd(root .. "/" .. file)
        vim.fn.bufload(bufnr)
        return bufnr
    end

    local function add_note(file, text)
        return store.add(store.load(root), {
            file = file,
            range = { start = 1, ["end"] = 1 },
            snippet = "alpha",
            text = text or "note",
            head_commit = "",
        })
    end

    local function show(file, bufnr)
        sessions[tab] = { tabpage = tab, git_root = root, modified = { path = file, bufnr = bufnr } }
        vim.api.nvim_exec_autocmds("User", { pattern = "CodeDiffRender", data = { tabpage = tab, path = file } })
    end

    local function close_diff()
        vim.api.nvim_exec_autocmds("User", { pattern = "CodeDiffClose", data = { tabpage = tab } })
        sessions[tab] = nil
    end

    before_each(function()
        vim.cmd("silent! only!")
        local dir = vim.fn.tempname()
        vim.fn.mkdir(dir, "p")
        vim.fn.system({ "git", "init", "-q", dir })
        root = vim.fn.systemlist({ "git", "-C", dir, "rev-parse", "--show-toplevel" })[1]
        store.set_base_dir(vim.fn.tempname())
        tab = vim.api.nvim_get_current_tabpage()
        review.setup()
    end)

    after_each(close_diff)

    it("moves markers and keymap to the file on screen, then removes them on close", function()
        local a, b = buffer_for("a.lua"), buffer_for("b.lua")
        add_note("a.lua")
        add_note("b.lua")

        show("a.lua", a)
        assert.are.equal(1, markers(a))
        assert.is_true(has_capture_map(a))

        show("b.lua", b)
        assert.are.equal(0, markers(a))
        assert.is_false(has_capture_map(a))
        assert.are.equal(1, markers(b))

        close_diff()
        assert.are.equal(0, markers(b))
        assert.is_false(has_capture_map(b))
    end)

    it("the purge keymap redraws an open diff", function()
        local a = buffer_for("a.lua")
        local note = add_note("a.lua")
        store.mark_submitted(store.load(root), note.id)
        show("a.lua", a)
        assert.are.equal(1, markers(a))

        vim.api.nvim_win_set_buf(0, a)
        local real_notify = vim.notify
        vim.notify = function() end
        for _, key in ipairs(require("plugins.codediff_review").keys) do
            if key[1] == "<leader>nP" then
                key[2]()
            end
        end
        vim.notify = real_notify
        assert.are.equal(0, markers(a))
    end)

    it("the purge keymap clears sent notes from inside the review buffer", function()
        buffer_for("a.lua")
        local note = add_note("a.lua")
        store.mark_submitted(store.load(root), note.id)
        review_buffer.open(root)

        local real_notify = vim.notify
        vim.notify = function() end
        for _, key in ipairs(require("plugins.codediff_review").keys) do
            if key[1] == "<leader>nP" then
                key[2]()
            end
        end
        vim.notify = real_notify
        assert.are.equal(0, #store.list(store.load(root)))
        assert.is_true(vim.fn.search("No notes yet", "nw") > 0)
    end)

    it("deleting in the review buffer redraws an open diff", function()
        local a = buffer_for("a.lua")
        add_note("a.lua")
        show("a.lua", a)
        review_buffer.open(root)
        vim.fn.search("alpha")

        local real_select = vim.ui.select
        vim.ui.select = function(_, _, on_choice)
            on_choice("Yes")
        end
        press("d")
        vim.ui.select = real_select
        assert.are.equal(0, markers(a))
    end)

    it("editing in the review buffer keeps multi-line text", function()
        local note = add_note("a.lua", "one\ntwo")
        review_buffer.open(root)
        vim.fn.search("alpha")
        press("e")
        vim.api.nvim_buf_set_lines(0, -1, -1, false, { "three" })
        press("<CR>")
        assert.are.equal("one\ntwo\nthree", store.get(store.load(root), note.id).text)
    end)

    it("opening the review twice focuses the existing window", function()
        review_buffer.open(root)
        local win, count = vim.api.nvim_get_current_win(), #vim.api.nvim_list_wins()
        vim.cmd("wincmd p")
        review_buffer.open(root)
        assert.are.equal(win, vim.api.nvim_get_current_win())
        assert.are.equal(count, #vim.api.nvim_list_wins())
    end)

    it("captures from a visual selection, even in an ordinary tab showing the file", function()
        local a = buffer_for("a.lua")
        show("a.lua", a)
        vim.cmd("tabnew")
        vim.api.nvim_win_set_buf(0, a)
        press("ggVj" .. (vim.g.mapleader or "\\") .. "nn")
        vim.cmd("stopinsert")
        vim.api.nvim_buf_set_lines(0, 0, -1, false, { "why?" })
        vim.cmd("write")
        local notes = store.list(store.load(root))
        assert.are.equal(1, #notes)
        assert.are.equal("alpha\nbeta", notes[1].snippet)
        assert.are.equal("why?", notes[1].text)
        assert.are.equal(1, markers(a))
        vim.wait(50)
        vim.cmd("tabclose")
    end)

    describe("in an ordinary file, with no diff open", function()
        local leader = vim.g.mapleader or "\\"

        local function open_file(file, lines)
            vim.fn.mkdir(vim.fs.dirname(root .. "/" .. file), "p")
            vim.fn.writefile(lines, root .. "/" .. file)
            vim.cmd("edit " .. root .. "/" .. file)
            return vim.api.nvim_get_current_buf()
        end

        it("captures a note on a line and marks it", function()
            local buf = open_file("src/a.lua", { "alpha", "beta" })
            vim.api.nvim_win_set_cursor(0, { 2, 0 })
            press(leader .. "nn")
            vim.cmd("stopinsert")
            vim.api.nvim_buf_set_lines(0, 0, -1, false, { "why?" })
            press("<CR>")
            local notes = store.list(store.load(root))
            assert.are.equal(1, #notes)
            assert.are.equal("src/a.lua", notes[1].file)
            assert.are.equal("beta", notes[1].snippet)
            assert.are.equal(1, markers(buf))
        end)

        it("shows existing notes and keeps them after a diff of the file closes", function()
            add_note("a.lua")
            local buf = open_file("a.lua", { "alpha" })
            assert.are.equal(1, markers(buf))
            show("a.lua", buf)
            close_diff()
            assert.are.equal(1, markers(buf))
            assert.is_true(has_capture_map(buf))
        end)

        it("follows code moved by an outside edit", function()
            add_note("a.lua")
            local buf = open_file("a.lua", { "alpha" })
            vim.fn.writefile({ "new", "longer", "alpha" }, root .. "/a.lua")
            vim.bo[buf].autoread = true
            vim.cmd("checktime")
            assert.are.equal("n1", ghost.note_at(buf, 3))
            assert.are.equal(1, markers(buf))
        end)

        it("leaves files outside a git repo alone", function()
            local path = vim.fn.tempname()
            vim.fn.writefile({ "alpha" }, path)
            vim.cmd("edit " .. path)
            assert.is_false(has_capture_map(vim.api.nvim_get_current_buf()))
        end)
    end)

    describe("in the diff", function()
        local buf
        local leader = vim.g.mapleader or "\\"

        before_each(function()
            vim.fn.writefile({ "alpha", "beta", "", "gamma", "delta" }, root .. "/a.lua")
            buf = vim.fn.bufadd(root .. "/a.lua")
            vim.fn.bufload(buf)
            local s = store.load(root)
            local function add(first, last, snippet, text)
                store.add(s, { file = "a.lua", range = { start = first, ["end"] = last }, snippet = snippet, text = text })
            end
            add(1, 2, "alpha\nbeta", "first note\nmore")
            add(5, 5, "delta", "second note")
            show("a.lua", buf)
            vim.api.nvim_win_set_buf(0, buf)
        end)

        local function line()
            return vim.api.nvim_win_get_cursor(0)[1]
        end

        it("shows the note text and a sign on every line of the range", function()
            local texts, signs = {}, {}
            for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, ghost.NS, 0, -1, { details = true })) do
                signs[#signs + 1] = mark[4].sign_text and mark[2] + 1
                if mark[4].virt_text then
                    texts[#texts + 1] = table.concat(vim.tbl_map(function(chunk)
                        return chunk[1]
                    end, mark[4].virt_text))
                end
            end
            assert.are.same({ 1, 2, 5 }, signs)
            assert.is_truthy(texts[1]:find("first note (+1 line)", 1, true))
        end)

        it("]n and [n move between notes and wrap", function()
            vim.api.nvim_win_set_cursor(0, { 1, 0 })
            press("]n")
            assert.are.equal(5, line())
            press("]n")
            assert.are.equal(1, line())
            press("[n")
            assert.are.equal(5, line())
        end)

        it("shows the full note after jumping to it, without taking focus", function()
            vim.api.nvim_win_set_cursor(0, { 5, 0 })
            press("[n")
            local shown
            vim.wait(1000, function()
                for _, win in ipairs(vim.api.nvim_list_wins()) do
                    if vim.api.nvim_win_get_config(win).relative ~= "" then
                        shown = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
                    end
                end
                return shown ~= nil
            end)
            assert.are.same({ "first note", "more" }, shown)
            assert.are.equal(buf, vim.api.nvim_get_current_buf())
        end)

        it("keeps the shown note while the cursor is on it, and closes it after", function()
            local function floats()
                return #vim.tbl_filter(function(win)
                    return vim.api.nvim_win_get_config(win).relative ~= ""
                end, vim.api.nvim_list_wins())
            end
            local function move_to(row)
                vim.api.nvim_win_set_cursor(0, { row, 0 })
                vim.api.nvim_exec_autocmds("CursorMoved", { buffer = buf })
            end
            vim.api.nvim_win_set_cursor(0, { 5, 0 })
            press("]n")
            move_to(1) -- the event the jump itself causes
            assert.are.equal(1, floats())
            move_to(2)
            assert.are.equal(1, floats())
            move_to(3)
            assert.are.equal(0, floats())
        end)

        it("cuts the inline note to its window", function()
            vim.cmd("vsplit")
            vim.api.nvim_win_set_width(0, 18)
            review.refresh()
            local mark = vim.api.nvim_buf_get_extmarks(buf, ghost.NS, 0, 0, { details = true })[1]
            local text = mark[4].virt_text[2][1]
            assert.is_truthy(text:find("…", 1, true))
            assert.is_nil(text:find("first note", 1, true))
            vim.cmd("close")
        end)

        it("edits the note on the cursor line, even its last line", function()
            vim.api.nvim_win_set_cursor(0, { 2, 0 })
            press(leader .. "nn")
            assert.are.same({ "first note", "more" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
            press("q")
        end)

        it("finds a note whose lines moved since the last redraw", function()
            vim.api.nvim_buf_set_lines(buf, 0, 0, false, { "new" })
            assert.are.equal("n2", ghost.note_at(buf, 6))
            assert.is_nil(ghost.note_at(buf, 5))
        end)

        it("adds a note on a line without one, but not on a blank line", function()
            local real_notify = vim.notify
            vim.notify = function() end
            vim.api.nvim_win_set_cursor(0, { 3, 0 })
            press(leader .. "nn")
            assert.are.equal(buf, vim.api.nvim_get_current_buf())
            vim.notify = real_notify

            vim.api.nvim_win_set_cursor(0, { 4, 0 })
            press(leader .. "nn")
            vim.cmd("stopinsert")
            vim.api.nvim_buf_set_lines(0, 0, -1, false, { "third" })
            press("<CR>")
            assert.are.equal("gamma", store.get(store.load(root), "n3").snippet)
        end)

        it("deletes the note on the cursor line", function()
            local real_select = vim.ui.select
            vim.ui.select = function(_, _, on_choice)
                on_choice("Yes")
            end
            vim.api.nvim_win_set_cursor(0, { 5, 0 })
            press(leader .. "nx")
            vim.ui.select = real_select
            assert.is_nil(store.get(store.load(root), "n2"))
            assert.are.equal(1, markers(buf))
        end)
    end)

    it("<CR> in the review buffer opens the file at the note when no diff is open", function()
        buffer_for("a.lua")
        store.add(store.load(root), { file = "a.lua", range = { start = 2, ["end"] = 2 }, snippet = "beta", text = "x" })
        vim.cmd("enew!")
        review_buffer.open(root)
        press("<CR>")
        assert.are.equal("a.lua", vim.fn.expand("%:t"))
        assert.are.equal(2, vim.api.nvim_win_get_cursor(0)[1])
    end)

    it("does not mistake note text for headings", function()
        buffer_for("a.lua")
        add_note("a.lua", "## not a heading")
        review_buffer.open(root)
        local row = vim.fn.search("## not", "n") - 1
        local ns = vim.api.nvim_get_namespaces()["codediff-review-ui"]
        for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, { row, 0 }, { row, -1 }, { details = true })) do
            assert.is_nil(mark[4].hl_group)
        end
    end)

    it("<Tab> switches between drafts and sent notes", function()
        buffer_for("a.lua")
        add_note("a.lua", "a draft")
        local sent = add_note("a.lua", "already sent")
        store.mark_submitted(store.load(root), sent.id)
        review_buffer.open(root)
        local function shows(text)
            return vim.fn.search(text, "nw") > 0
        end
        assert.is_true(shows("a draft"))
        assert.is_false(shows("already sent"))

        press("<Tab>")
        assert.is_true(shows("already sent"))
        assert.is_false(shows("a draft"))
        assert.is_truthy(review_buffer.statusline():find("note 1 of 1", 1, true))

        press("<Tab>")
        assert.is_true(shows("a draft"))
    end)

    it("drops key hints that do not fit, and says which note the cursor is on", function()
        buffer_for("a.lua")
        add_note("a.lua", "one")
        add_note("a.lua", "two")
        review_buffer.open(root)
        press("]n")
        assert.is_truthy(review_buffer.statusline():find("note 2 of 2", 1, true))
        assert.is_truthy(review_buffer.winbar():find("send to Claude", 1, true))

        vim.cmd("vsplit")
        vim.api.nvim_win_set_width(0, 55)
        local bar = review_buffer.winbar()
        assert.is_truthy(bar:find("2 drafts", 1, true))
        assert.is_truthy(bar:find("send to Claude", 1, true))
        assert.is_nil(bar:find("close", 1, true))
    end)

    it("keeps the cursor on its note when the review is redrawn", function()
        buffer_for("a.lua")
        local s = store.load(root)
        store.add(s, { file = "a.lua", range = { start = 1, ["end"] = 1 }, snippet = "alpha", text = "one" })
        store.add(s, { file = "a.lua", range = { start = 2, ["end"] = 2 }, snippet = "beta", text = "two" })
        review_buffer.open(root)
        press("]n")
        assert.are.equal("L2", vim.trim(vim.api.nvim_get_current_line()))

        store.update(store.load(root), "n1", { text = "one\nlonger\nnow" })
        review_buffer.refresh()
        assert.are.equal("L2", vim.trim(vim.api.nvim_get_current_line()))

        store.delete(store.load(root), "n2")
        review_buffer.refresh()
        assert.are.equal("L1", vim.trim(vim.api.nvim_get_current_line()))
    end)
end)

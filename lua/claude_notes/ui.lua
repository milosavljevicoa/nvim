-- Shared presentation: notifications, and how a note's state looks everywhere
-- (diff markers, notes buffer, quickfix, Telescope).

local sending = require("claude_notes.sending")
local store_api = require("claude_notes.store")

local M = {}

function M.notify(msg, level)
    vim.notify(msg, level or vim.log.levels.INFO, { title = "Claude Notes" })
end

function M.warn(msg)
    M.notify(msg, vim.log.levels.WARN)
end

--- Ask a yes/no question and run `on_yes` only when it is answered "Yes".
--- @param question string
--- @param on_yes fun()
function M.confirm(question, on_yes)
    vim.ui.select({ "Yes", "No" }, { prompt = question }, function(choice)
        if choice == "Yes" then
            on_yes()
        end
    end)
end

M.STATES = {
    draft = { icon = "󰆉", label = "draft", hl = "ClaudeNotesDraft" },
    sending = { icon = "󰔟", label = "sending", hl = "ClaudeNotesSending" },
    sent = { icon = "󰍡", label = "sent", hl = "ClaudeNotesSent" },
    orphaned = { icon = "󰀦", label = "orphaned", hl = "ClaudeNotesOrphan" },
}

-- Badge: the state's colour on a faint tint of itself.
for _, state in pairs(M.STATES) do
    state.badge_hl = state.hl .. "Badge"
    state.tab_hl = state.hl .. "Tab" -- solid: the view being shown
end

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

local SUMMARY_WIDTH = 60
local MIN_SUMMARY_WIDTH = 12 -- below this, the text matters more than "(+2 lines)"

-- Cut text to a display width, ending in "…" when something was cut.
local function truncate(text, width)
    if vim.fn.strdisplaywidth(text) <= width then
        return text
    end
    local chars = vim.fn.strchars(text)
    repeat
        chars = chars - 1
        text = vim.fn.strcharpart(text, 0, chars)
    until chars <= 0 or vim.fn.strdisplaywidth(text) < width
    return vim.trim(text) .. "…"
end

--- One-line version of a note body: "Handle the nil case… (+2 lines)".
--- @param text string|nil
--- @param max_width integer|nil display columns it may take (default 60)
--- @return string
function M.summary(text, max_width)
    local width = max_width or SUMMARY_WIDTH
    local line, suffix = M.first_line(text), ""
    local _, more = (text or ""):gsub("\n", "")
    if more > 0 then
        suffix = (" (+%s)"):format(M.plural(more, "line"))
        if width - #suffix < MIN_SUMMARY_WIDTH then
            line, suffix = line .. "…", ""
        end
    end
    return truncate(line, width - #suffix) .. suffix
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

--- "3 drafts", "1 draft".
--- @param count integer
--- @param noun string
--- @return string
function M.plural(count, noun)
    return ("%d %s%s"):format(count, noun, count == 1 and "" or "s")
end

--- Key hints as { text, highlight } chunks, styled the same in every view.
--- @param keys table[] list of { key, what it does }
--- @return table[] chunks
function M.key_hints(keys)
    local chunks = {}
    for _, key in ipairs(keys) do
        chunks[#chunks + 1] = { " " .. key[1], "ClaudeNotesKey" }
        chunks[#chunks + 1] = { " " .. key[2] .. " ", "ClaudeNotesHelp" }
    end
    return chunks
end

--- Display width of { text, highlight } chunks.
--- @param chunks table[]
--- @return integer
function M.chunks_width(chunks)
    local width = 0
    for _, chunk in ipairs(chunks) do
        width = width + vim.fn.strdisplaywidth(chunk[1])
    end
    return width
end

M.FLOAT_BORDER = 2 -- rows or columns a float's border adds

--- Screen rows a float can cover: all but the statusline and the command line.
--- @return integer
function M.float_rows()
    return vim.o.lines - vim.o.cmdheight - 1
end

--- Window options shared by the note floats.
--- @param win integer
--- @param border_hl string highlight group for the border
function M.style_float(win, border_hl)
    vim.wo[win].wrap = true
    vim.wo[win].linebreak = true
    vim.wo[win].statuscolumn = "%#NormalFloat# " -- keeps the text off the border
    vim.wo[win].winhighlight = "FloatBorder:" .. border_hl
end

local function color(group, attribute)
    return vim.api.nvim_get_hl(0, { name = group, link = false })[attribute]
end

-- Mix `amount` (0..1) of one 24-bit colour into another.
local function blend(over, base, amount)
    local mixed = 0
    for _, unit in ipairs({ 0x10000, 0x100, 1 }) do
        local top = math.floor(over / unit) % 0x100
        local bottom = math.floor(base / unit) % 0x100
        mixed = mixed + math.floor(top * amount + bottom * (1 - amount) + 0.5) * unit
    end
    return mixed
end

--- Define our highlight groups from the colorscheme's own colours. default=true
--- lets a colorscheme or user override win.
function M.ensure_highlights()
    local function define(group, spec)
        spec.default = true
        vim.api.nvim_set_hl(0, group, spec)
    end

    local links = {
        ClaudeNotesDraft = "DiagnosticInfo",
        ClaudeNotesSending = "DiagnosticHint",
        ClaudeNotesSent = "Comment",
        ClaudeNotesOrphan = "DiagnosticWarn",
        ClaudeNotesTitle = "Title",
        ClaudeNotesKey = "Special",
        ClaudeNotesFile = "Directory",
        ClaudeNotesRange = "Number",
    }
    for group, target in pairs(links) do
        define(group, { link = target })
    end

    -- Colour only: these groups often add italics or a gutter background.
    define("ClaudeNotesHelp", { fg = color("Comment", "fg") })
    define("ClaudeNotesSnippet", { fg = color("Comment", "fg") })
    define("ClaudeNotesLineNr", { fg = color("LineNr", "fg") })

    -- A transparent Normal has no colours to mix with.
    local dark = vim.o.background == "dark"
    local bg = color("Normal", "bg") or (dark and 0x000000 or 0xffffff)
    local fg = color("Normal", "fg") or (dark and 0xffffff or 0x000000)
    define("ClaudeNotesCode", { bg = blend(fg, bg, 0.05) })
    define("ClaudeNotesHeading", { bg = blend(color("Directory", "fg") or fg, bg, 0.15) })
    for _, state in pairs(M.STATES) do
        local accent = color(state.hl, "fg") or fg
        define(state.badge_hl, { fg = accent, bg = blend(accent, bg, 0.2) })
        define(state.tab_hl, { fg = bg, bg = accent, bold = true })
    end
end

return M

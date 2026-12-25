-- Resize mode, modelled on herdr's prefix+r: h/j/k/l or the arrows move a border
-- of the current window until <Esc>, q, <CR> or r. Other keys are ignored.
local M = {}

local STEP = 0.05
-- The trailing %< cuts the end in a narrow window, so the label always shows.
local STATUSLINE = "%#IncSearch# RESIZE %* hjkl/arrows  Esc/q: done%<"

local EXIT_KEYS = {
    [vim.keycode("<Esc>")] = true,
    [vim.keycode("<CR>")] = true,
    [vim.keycode("<C-c>")] = true,
    q = true,
    r = true,
}

local DIRECTION_KEYS = {
    h = "h",
    j = "j",
    k = "k",
    l = "l",
    [vim.keycode("<Left>")] = "h",
    [vim.keycode("<Down>")] = "j",
    [vim.keycode("<Up>")] = "k",
    [vim.keycode("<Right>")] = "l",
}

-- `before` and `after` are the sides of the window along the axis. `move` shifts
-- the border on the `after` side of a window.
local HORIZONTAL = { before = "h", after = "l", move = vim.fn.win_move_separator, size = "columns" }
local VERTICAL = { before = "k", after = "j", move = vim.fn.win_move_statusline, size = "lines" }
local AXES = { h = HORIZONTAL, l = HORIZONTAL, k = VERTICAL, j = VERTICAL }

-- The window whose `after` border is the border on `side` of the current window,
-- or nil if there is no window on that side.
local function border_owner(axis, side)
    local current, neighbour = vim.fn.winnr(), vim.fn.winnr(side)
    if neighbour == current then
        return nil
    end
    return side == axis.after and current or neighbour
end

-- Move the border on the `direction` side of the current window that way. At the
-- edge of the screen, move the border on the opposite side instead.
function M.move_border(direction)
    if vim.api.nvim_win_get_config(0).relative ~= "" then
        return
    end
    local axis = AXES[direction]
    local opposite = direction == axis.after and axis.before or axis.after
    local owner = border_owner(axis, direction) or border_owner(axis, opposite)
    if not owner then
        return
    end
    local step = math.max(1, math.floor(vim.o[axis.size] * STEP + 0.5))
    axis.move(owner, direction == axis.after and step or -step)
end

local function read_keys()
    while true do
        vim.cmd.redraw()
        local ok, key = pcall(vim.fn.getcharstr)
        if not ok or EXIT_KEYS[key] then
            return
        end
        if DIRECTION_KEYS[key] then
            M.move_border(DIRECTION_KEYS[key])
        end
    end
end

function M.start()
    local win = vim.api.nvim_get_current_win()
    local scope = { win = win, scope = "local" }
    local statusline = vim.api.nvim_get_option_value("statusline", scope)
    vim.api.nvim_set_option_value("statusline", STATUSLINE, scope)

    local ok, err = pcall(read_keys)

    if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_set_option_value("statusline", statusline, scope)
    end
    vim.cmd.redraw()
    if not ok then
        error(err, 0)
    end
end

return M

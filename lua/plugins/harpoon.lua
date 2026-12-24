local BOOKMARK_SLOTS = 4

local keys = {
    { "<leader>ha", function() require("harpoon"):list():add() end, desc = "Harpoon add file" },
    {
        "<leader>hh",
        function()
            local harpoon = require("harpoon")
            harpoon.ui:toggle_quick_menu(harpoon:list(), { border = "rounded" })
        end,
        desc = "Harpoon menu",
    },
    { "<leader>hp", function() require("harpoon"):list():prev() end, desc = "Harpoon previous" },
    { "<leader>hn", function() require("harpoon"):list():next() end, desc = "Harpoon next" },
}

for slot = 1, BOOKMARK_SLOTS do
    keys[#keys + 1] = {
        "<leader>" .. slot,
        function() require("harpoon"):list():select(slot) end,
        desc = "Harpoon to file " .. slot,
    }
end

return {
    {
        "ThePrimeagen/harpoon",
        branch = "harpoon2",
        dependencies = { "nvim-lua/plenary.nvim" },
        config = function()
            require("harpoon"):setup({})
        end,
        keys = keys,
    },
}

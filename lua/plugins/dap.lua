-- Debugging: nvim-dap + dap-ui for Go (delve) and Node/server-side TypeScript
-- (pwa-node via js-debug-adapter). Rust debugging is NOT configured here: it is
-- driven by rustaceanvim (spec 05) via codelldb, reusing this nvim-dap runtime.
--
-- Adapters are tools, not LSP servers, so mason-lspconfig does not install them.
-- The user must install them once via mason:
--     :MasonInstall delve js-debug-adapter
-- (codelldb for Rust is also a mason package, but rustaceanvim owns that wiring.)
-- dap-go expects `dlv` on PATH; mason's bin dir is prepended to PATH below so a
-- mason-installed delve is found without extra config.

return {
    {
        "mfussenegger/nvim-dap",
        dependencies = {
            {
                "rcarriga/nvim-dap-ui",
                dependencies = { "nvim-neotest/nvim-nio" },
            },
            { "leoluz/nvim-dap-go" },
        },
        keys = {
            -- Verbatim from old config.
            { "<F10>", function() require("dap").continue() end, desc = "Debug: Continue" },
            { "<F11>", function() require("dap").step_into() end, desc = "Debug: Step Into" },
            { "<F12>", function() require("dap").step_over() end, desc = "Debug: Step Over" },
            -- New, leader-prefixed to match the config dialect.
            { "<leader>db", function() require("dap").toggle_breakpoint() end, desc = "Toggle Breakpoint" },
            { "<leader>dc", function() require("dap").continue() end, desc = "Debug: Continue" },
            { "<leader>du", function() require("dapui").toggle() end, desc = "Toggle DAP UI" },
        },
        config = function()
            local dap = require("dap")
            local dapui = require("dapui")

            dapui.setup({ floating = { border = "rounded" } })

            -- Auto open/close dap-ui on session start/stop.
            dap.listeners.before.attach.dapui_config = function() dapui.open() end
            dap.listeners.before.launch.dapui_config = function() dapui.open() end
            dap.listeners.before.event_terminated.dapui_config = function() dapui.close() end
            dap.listeners.before.event_exited.dapui_config = function() dapui.close() end

            -- Make mason-installed adapters (dlv) discoverable on PATH.
            vim.env.PATH = vim.fn.stdpath("data") .. "/mason/bin:" .. vim.env.PATH

            -- Go: wires the delve adapter and Go launch configs. Needs `dlv` on PATH.
            require("dap-go").setup()

            -- Node / server-side TypeScript: pwa-node via js-debug-adapter (mason).
            -- The mason package exposes a `js-debug-adapter` executable (DAP server).
            dap.adapters["pwa-node"] = {
                type = "server",
                host = "127.0.0.1",
                port = "${port}",
                executable = {
                    command = vim.fn.stdpath("data") .. "/mason/bin/js-debug-adapter",
                    args = { "${port}" },
                },
            }

            for _, lang in ipairs({ "typescript", "javascript" }) do
                dap.configurations[lang] = {
                    {
                        type = "pwa-node",
                        request = "launch",
                        name = "Launch file (Node)",
                        program = "${file}",
                        cwd = "${workspaceFolder}",
                        sourceMaps = true,
                    },
                }
            end

            -- Browser / React (pwa-chrome) debugging is deferred. To add it later:
            -- install the chrome adapter, define a `pwa-chrome` adapter + a
            -- `request = "launch"` config pointing `url` at a running dev server,
            -- with sourceMaps = true so breakpoints map back to .ts/.tsx sources.
        end,
    },
}

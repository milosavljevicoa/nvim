# nvim-config

Personal Neovim configuration built on [lazy.nvim](https://github.com/folke/lazy.nvim).

## Philosophy

This config treats Neovim as a **code reviewer and navigator**, not a primary editor. The actual coding is delegated to Claude Code or another LLM — Neovim's job is to explore the codebase, understand context, review changes, and feed precise references back to the AI. Keybindings and features are oriented around that workflow: quickly jumping to relevant code, scoping searches to a project, and copying exact file and line references.

### Theme
[Kanagawa](https://github.com/rebelot/kanagawa.nvim) colorscheme with full true-color support.

### Language Support
Full language server integration for **Lua, TypeScript/JavaScript, Go, Rust, C#, JSON, HTML, and CSS** — servers install automatically on first use. Each language gets go-to-definition, find references, hover docs, rename, code actions, and formatting. Inlay hints (parameter names, return types) show inline and can be toggled. Code lens displays reference counts and run/debug actions directly in the buffer.

### Project Scoping
Pin a project root and constrain file search and grep to it. Switch roots on the fly or infer one from the current file's location.

### File Navigation
- **Harpoon** — bookmark up to 4 files and jump to them instantly with `<leader>1–4`. Cycle through bookmarks or open the menu to reorder.
- **Flash** — jump anywhere on screen with labeled targets: by character, word, line, or Treesitter syntax node. Works in visual and operator-pending mode.
- **File tree** — neo-tree sidebar with dotfiles and gitignored files visible. A separate git-status tree shows all changed files at a glance.

### Debugging
Visual debugger UI for **Go** (Delve) and **Node/TypeScript** (js-debug-adapter), with Rust debugging handled natively. Set breakpoints, step through code, and get a full DAP panel that opens and closes automatically with the debug session.

### Tests
The notes module (`lua/claude_notes`) has specs that run headlessly with plenary, from the repo root:

```sh
nvim --headless --noplugin -u tests/minimal_init.lua -c "PlenaryBustedDirectory tests/ {minimal_init='tests/minimal_init.lua', sequential=true}"
```

### Clipboard Helpers
Copy the current file's relative path, or copy a `file:L10–L14` line-range reference from a visual selection — useful for sharing exact code locations.

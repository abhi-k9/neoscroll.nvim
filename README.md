# Neoscroll

Smooth scrolling for Neovim 0.12.0 and later. Press `<C-d>` or `<C-u>` to move
half a page, or `zz` to bring the current line to the center. Neoscroll animates
the cursor and viewport and can scroll another split while you keep typing in
the current one. [Watch the scrolling demo](https://user-images.githubusercontent.com/41967813/121818668-cc80-11eb-8c3a-45a4767b8f05.mp4)

## Installation

For Neovim 0.8–0.11, pin your plugin manager to the last compatible revision.
[Commit 1745c99](https://github.com/abhi-k9/neoscroll.nvim/commit/1745c990dda22abdefc71f6c49c22a9be04edfb3)

With lazy.nvim, add this plugin spec to your configuration. `opts = {}` calls
`setup()` and installs the default mappings.

```lua
return {
  "abhi-k9/neoscroll.nvim",
  opts = {},
}
```

With vim-plug, use `Plug 'abhi-k9/neoscroll.nvim'`. With Packer, use
`use 'abhi-k9/neoscroll.nvim'`. After the plugin loads, call the following from
your Neovim configuration.

```lua
require("neoscroll").setup()
```

Open `:help neoscroll` for the full reference. To check which plugin owns a key
in your current setup, run `:verbose nmap <C-d>`.

## Default mappings

These keys are installed in Normal and Visual modes. Times are in
milliseconds, before applying `duration_multiplier`.

| Keys | Motion | Default timing |
| --- | --- | --- |
| `<C-u>` / `<C-d>` | Move up / down by the target window's `'scroll'` setting (usually half its height) | 250 ms |
| `<C-b>` / `<C-f>` | Move up / down one window height | 450 ms |
| `<C-y>` / `<C-e>` | Scroll the viewport up / down by 10% of its height | 100 ms |
| `zt` / `zz` / `zb` | Place the cursor line near the top / center / bottom of the window | 250 ms per half-window of travel |

On downward page scrolls, the viewport normally stops once the last line is
visible. The cursor can then continue toward EOF. Repeated page presses extend an
active scroll. Pressing the opposite direction brakes it.

## Options

Enable centered half-pages to reach the destination of `<C-d>zz` or `<C-u>zz`
in one animation. To animate `gg` and `G` as well, include them in the mapping
list. The list replaces the defaults, so include each key you want the plugin
to own. For lazy.nvim, put the same settings in the plugin's `opts` table.

```lua
require("neoscroll").setup({
  center_half_page = true,
  mappings = {
    "<C-u>", "<C-d>", "<C-b>", "<C-f>", "<C-y>", "<C-e>",
    "zt", "zz", "zb", "gg", "G",
  },
})
```

Try `42gg` to jump to line 42 and `<C-o>` to go back. Buffer jumps use a
250 ms duration regardless of file length. They preserve native counts and
jumplist behavior.

| To change | Setting |
| --- | --- |
| Speed for all motions | `duration_multiplier = 0.5` halves the requested time. The default is `1.0`. |
| How motion slows near its destination | Set `easing` to `"sine"`, `"quadratic"`, `"cubic"`, `"quartic"`, `"quintic"`, or `"circular"`. The default is `"linear"`. |
| Cursor visibility | `hide_cursor = false` keeps the cursor visible while it moves. |
| Behavior near file boundaries | `stop_eof` controls the viewport, `cursor_scrolls_alone` controls further cursor movement, and `respect_scrolloff` applies the scroll margin. See `:help neoscroll-options`. |
| Highlighting cost in a heavy buffer | Run `:NeoscrollEnableBufferPM` to pause highlighting during cursor-moving animations in that buffer. |

## Custom mappings

Use `mappings = {}` on initial setup to supply your own keys. In this example
`<C-d>` centers one half-page scroll and `<leader>k` scrolls the viewport
upward by a quarter of its height. A negative distance moves up. An integer is
a row count, so `1` means one row and `0.25` means a quarter-window.

```lua
local neoscroll = require("neoscroll")
neoscroll.setup({ mappings = {} })

vim.keymap.set({ "n", "x" }, "<C-d>", function()
  neoscroll.ctrl_d({ center = true, duration = 180, easing = "sine" })
end, { desc = "Scroll down and center" })

vim.keymap.set("n", "<leader>k", function()
  neoscroll.scroll(-0.25, { move_cursor = false, duration = 120 })
end, { desc = "Scroll the viewport up" })
```

For per-motion side effects, pass `info` to a helper and use `pre_hook` and
`post_hook`. See `:help neoscroll-hooks` for an example that restores a window's
original cursor-line setting after the animation.

## Scroll another window

Pass its window ID as `winid`. With two splits, this scrolls the other window by
its own half-page distance while keeping keyboard focus where it is.

```lua
for _, winid in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
  if winid ~= vim.api.nvim_get_current_win() then
    require("neoscroll").ctrl_d({ winid = winid, duration = 180 })
    break
  end
end
```

## Telescope buffer previews

Pass `neoscroll.telescope_scroll_fn` to a custom Telescope buffer previewer.
This example opens the buffers picker with an animated preview.

```lua
local previewers = require("telescope.previewers")
local conf = require("telescope.config").values
local previewer = previewers.new_buffer_previewer({
  scroll_fn = require("neoscroll").telescope_scroll_fn,
  define_preview = function(self, entry)
    local path = require("telescope.from_entry").path(entry, true, false)
    if path and path ~= "" then
      conf.buffer_previewer_maker(path, self.state.bufnr, { winid = self.state.winid })
    end
  end,
})
require("telescope.builtin").buffers({ previewer = previewer })
```

Set `telescope_scroll_opts = { duration = 150, easing = "sine" }` in Neoscroll
setup to customize preview scrolling. The helper targets the preview window
while keyboard focus stays in the picker.

## Interruptions and accessibility

Use `reduced_motion = true` to finish motions synchronously. A per-call
`duration = 0` and macro playback also finish before the next command.
Entering Insert, Replace or Select mode cancels a running motion. Select
mode keeps its native keys. Use `require("neoscroll").stop()` to cancel
explicitly or `is_scrolling(winid)` to check another window.

## Development

### Try a local change

From the root of your clone, open this README with the checkout on Neovim's
runtime path. This loads the local code with a clean configuration. Press
`<C-d>` to try the half-page mapping. Quit and rerun after editing Lua files.

```sh
nvim -u NONE -i NONE --cmd 'set rtp^=.' -c 'lua require("neoscroll").setup()' README.md
```

### Follow a keypress

1. Start with `setup()` and `ctrl_d()` in the public entry point. Setup installs
   the configured mappings. By default, `ctrl_d()` reads the target window's
   `'scroll'` setting and passes a distance to `new_scroll()`.
   [Entry point](lua/neoscroll/init.lua) · [Configuration](lua/neoscroll/config.lua)
2. For each relative step, the plugin measures visible rows and decides whether
   to move the viewport, the cursor, or both. If the last line is already on
   screen, for example, the cursor may still have room to move.
   [Window measurements](lua/neoscroll/window.lua) · [Boundary rules](lua/neoscroll/logic.lua)
3. For a centered half-page or a jump such as `42gg`, the plugin lets Neovim
   execute the native command, saves the destination, restores the starting view,
   and animates between them. Both motion paths use the same per-window timer
   and release temporary editor settings when the animation ends.
   [Native destinations](lua/neoscroll/view.lua) · [Frames and cleanup](lua/neoscroll/scroll.lua)

### Run the tests

The tests need Neovim and plenary.nvim. From the repository root, put the
Plenary revision used by CI in a sibling directory. Run these two commands once.

```sh
git clone https://github.com/nvim-lua/plenary.nvim.git ../plenary.nvim
git -C ../plenary.nvim checkout --detach 74b06c6c75e4eeb3108ec01852001636d85a932b
```

Run the full suite from the same directory. This command also works without
a plugin manager or a personal Neovim configuration.

```sh
nvim --headless -i NONE -u NONE --cmd 'set rtp+=../plenary.nvim' \
  -c 'runtime plugin/plenary.vim' \
  -c "PlenaryBustedDirectory lua/tests {minimal_init = 'lua/tests/minimal_init.vim'}"
```

For a single spec, replace the final command with
`-c 'PlenaryBustedFile lua/tests/frame_spec.lua'`. With Plenary loaded by your
usual Neovim configuration, `just test` also runs the full suite.

- `scroll_spec.lua` checks round trips under all eight combinations of
  `stop_eof`, `respect_scrolloff`, and `cursor_scrolls_alone`.
- `frame_spec.lua` covers timing and repeated input. `screen_rows_spec.lua`
  covers wrapped and virtual rows.
- `window_target_spec.lua` checks split windows, Telescope targets, and cleanup.

When adding a motion test, call `require("tests.wait_for_scroll")()` before
checking the final view. This waits for the current window's animation to end.
Pass `(timeout_ms, winid)` to wait for another window.

CI tests Neovim 0.12.0, 0.13.0, and the latest stable release. [Test suites](lua/tests) · [CI workflow](.github/workflows/tests.yml)

## Acknowledgements

Neoscroll was inspired by vim-smoothie and neo-smooth-scroll.nvim.
[vim-smoothie](https://github.com/psliwka/vim-smoothie) · [neo-smooth-scroll.nvim](https://github.com/cossonleo/neo-smooth-scroll.nvim)

# Neoscroll

Smooth scrolling for Neovim 0.12.0 and later. Press `<C-d>` or `<C-u>` to move
half a page, or `zz` to bring the current line to the center. Neoscroll animates
the cursor and viewport and can scroll another split while you keep typing in
the current one. [Watch the scrolling demo](https://user-images.githubusercontent.com/41967813/121818668-7b36c800-cc80-11eb-8c3a-45a4767b8f05.mp4)

Upgrading an existing configuration? See the [changelog](CHANGELOG.md) and
[migration notes](#migrating-an-existing-setup).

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

With vim-plug, use `Plug 'abhi-k9/neoscroll.nvim'`. After the plugin loads,
call the following from your Neovim configuration.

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
| `<C-b>` / `<C-f>` | Move one window height by default, or a [native page](#native-full-pages) | 450 ms |
| `<C-y>` / `<C-e>` | Scroll the viewport up / down by 10% of its height | 100 ms |
| `zt` / `zz` / `zb` | Place the cursor line near the top / center / bottom of the window | 250 ms per half-window of travel |

On downward page scrolls, the viewport normally stops once the last line is
visible. The cursor can then continue toward EOF. Repeated page presses extend an
active relative scroll. The opposite direction cancels pending travel first.
With a large `scrolloff` such as 999, Neovim keeps the cursor near the center
even for `zt` and `zb`. Repeating an alignment replaces its destination.

**Counts use native Neovim semantics.** For example, `3<C-d>` moves three
lines and sets the window's `scroll` option to 3 for subsequent half-pages.
`2<C-f>` uses two native pages, `4<C-e>` scrolls four lines, and `42zz`
centers line 42. The boundary settings apply to relative motions.

### Native full pages

Set `native_full_page = true` to animate the destination Neovim chooses for
`<C-f>` and `<C-b>`. On a plain page, two rows usually remain visible from
the previous page. Neovim also chooses the cursor position, which depends
on the direction, `scrolloff`, folds, wrapping and the window size.

```lua
require("neoscroll").setup({
  mappings = { "<C-f>", "<C-b>", "<C-d>", "<C-u>", "zt", "zz", "zb" },
  native_full_page = true,
  center_half_page = true,
  duration = function(ctx) return math.min(155, 10 * ctx.distance) end,
  easing = function(t) return (1 - math.cos(math.pi * t)) / 2 end,
})
```

This list leaves `<C-e>` and `<C-y>` to Neovim. With the default mapping
list you only need to set `native_full_page`. The option also applies to
`ctrl_f()` and `ctrl_b()`. It defaults to `false` to preserve the historical
window-height motion. Counts such as `2<C-f>` use native pages either way.

With both options enabled, full pages and centered half-pages share the
pending view in each window. For example, `<C-f><C-b>` can restore the
original viewport with the cursor on a different row. Pressing `zz`, `zt`
or `zb` during a page aligns the pending cursor. Switching commands resets
repeat acceleration. Explicit cancellation discards the pending view.

The mapping requests 450 ms. A duration callback can shorten that time or
return zero for immediate movement. A per-call curve overrides global easing.

### Repeating and reversing centered half-pages

With `center_half_page = true`, each press starts from where the preceding
key would finish. The animation continues from the visible frame, so it
can turn around without jumping to the previous target. Starting centered
on line 401 with `scroll=15` in a file of short lines gives these results.

| Input | Native destinations in order | Final line |
| --- | --- | --- |
| `<C-d><C-d><C-d>` | 416 → 431 → 446 | 446 |
| `<C-d><C-u>` | 416 → 401 | 401 |
| `2<C-d>7<C-u>` | 403 → 396 | 396 |

The last example leaves `scroll=7`. Near a boundary, across folds, or with
wrapped lines, opposite keys may land elsewhere. Neovim resolves each step
using the current window. A reversal resets repeat acceleration. If the view
is already at the new destination, the animation ends immediately.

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

### Defaults

You can omit any of these settings. Later `setup()` calls retain omitted
values. Lists replace their previous contents. Removing a key from `mappings`
removes the plugin's global binding if Neoscroll still owns it.

```lua
require("neoscroll").setup({
  mappings = { "<C-u>", "<C-d>", "<C-b>", "<C-f>", "<C-y>", "<C-e>", "zt", "zz", "zb" },
  hide_cursor = true,
  stop_eof = true,
  respect_scrolloff = false,
  cursor_scrolls_alone = true,
  center_half_page = false,
  native_full_page = false,
  reduced_motion = false,
  repeat_acceleration = 0.25,
  duration_multiplier = 1.0,
  duration = nil, -- optional callback
  easing = "linear",
  performance_mode = false,
  ignored_events = { "WinScrolled", "CursorMoved" },
  excluded_filetypes = {},
  excluded_buftypes = {},
  pre_hook = nil,
  post_hook = nil,
  telescope_scroll_opts = { duration = 250 },
})
```

### Timing callbacks

Repeating a relative scroll or the same page command adds 25% to playback
speed, up to twice the initial speed. Set `repeat_acceleration = 0` to disable
that increase. For a consistent speed across differently sized windows,
compute the duration from the requested distance. This example takes about
six milliseconds per row, bounded between 60 and 300 milliseconds.

```lua
require("neoscroll").setup({
  duration = function(ctx)
    return math.max(60, math.min(300, 6 * ctx.distance))
  end,
  easing = function(t)
    return t * t * (3 - 2 * t)
  end,
})
```

A per-call `duration` function overrides the global callback. Numeric requests
reach the callback as `ctx.duration`. See `:help neoscroll-duration` for all
fields. Timing callbacks should return finite numbers and avoid editing the
window. Use `duration = false` in a later setup call to clear the callback.

## Custom mappings

Use `mappings = {}` to supply your own keys. In this example
`<C-d>` centers one half-page scroll and `<leader>k` scrolls the viewport
upward by a quarter of its height. A negative distance moves up. An integer is
a row count, so `1` means one row and `0.25` means a quarter-window.

```lua
local neoscroll = require("neoscroll")
neoscroll.setup({ mappings = {} })

vim.keymap.set({ "n", "x" }, "<C-d>", function()
  neoscroll.ctrl_d({ center = true, duration = 180, easing = "sine", count = vim.v.count })
end, { desc = "Scroll down and center" })

vim.keymap.set("n", "<leader>k", function()
  neoscroll.scroll(-0.25, { move_cursor = false, duration = 120 })
end, { desc = "Scroll the viewport up" })
```

To move the cursor down five displayed rows and let the view follow only
when needed, call `require("neoscroll").scroll(5, { cursor_only = true })`.
For the opposite behavior, `move_cursor = false` moves the viewport.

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
while keyboard focus stays in the picker. Scroll requests are ignored while
the preview window is missing or displays a different buffer.

## Exclusions and which-key

Built-in mappings provide descriptions that which-key can display.
To keep native navigation inside temporary buffers, use the filetypes and
buffer types in your configuration. Check them with `:set filetype? buftype?`.

```lua
require("neoscroll").setup({
  excluded_filetypes = { "which_key", "help" },
  excluded_buftypes = { "terminal" },
})
```

For one buffer, set `vim.b.neoscroll_disabled = true`. Excluded buffers use
the native mapped command, including counts. Direct Lua calls still reach
their destination synchronously. Buffer-local bindings take precedence.
For lazy.nvim, put these options directly into `opts`.

## Interruptions and accessibility

Use `reduced_motion = true` to finish motions synchronously. A per-call
`duration = 0` and macro playback also finish before the next command.
Entering Insert, Replace or Select mode cancels a running motion. Select
mode keeps its native keys. Use `require("neoscroll").stop()` to cancel
explicitly or `require("neoscroll").is_scrolling(winid)` to check another window.
Moving the cursor or viewport manually, editing text, or leaving the target
window also interrupts the animation.
An interruption discards the pending destination. The next motion starts
from the resulting view. Switching between native and relative scrolling
also starts a new motion.

Native destinations are computed when a key arrives. Resizing or changing
folds can reflow that view. With narrow, wrapped text containing tabs and
wide characters, Neovim can report a different cursor screen row after
restoring its own saved view. The plugin restores the saved byte column,
preferred column and viewport.

Immediate motions run hooks and skip intermediate frames. Very large relative
motions can occupy the editor until they finish. Use `gg` or `G` for long jumps.

## Troubleshooting

Run `:checkhealth neoscroll` to check setup, options and mapping conflicts.

| Symptom | What to check |
| --- | --- |
| A key runs another plugin | Inspect `:verbose nmap <C-d>` and `:verbose xmap <C-d>`. Remove the key from `mappings` if another plugin should own it. |
| The cursor looks hidden | Call `:lua require("neoscroll").stop()`. Check `:verbose set guicursor?` and try `hide_cursor = false`. |
| A split misses events | Check `:setlocal eventignorewin?` and try `ignored_events = {}`. Neoscroll leaves global `eventignore` untouched. |
| Scrolling stutters in a highlighted buffer | Try `:NeoscrollEnableBufferPM` to temporarily suspend highlighting during motion. `:NeoscrollDisableBufferPM` disables it for that buffer. |
| Motion finishes immediately | Check `reduced_motion`, `duration_multiplier`, exclusions, and whether a macro is playing. |

## Migrating an existing setup

- Use `easing` in place of `easing_function`. Remove `use_local_scrolloff`.
  Neovim resolves the window override and inherited global value.
- Convert `scroll(10, true, 150)` to `scroll(10, { duration = 150 })`.
  Replace `set_mappings()` with `vim.keymap.set` as shown above. Legacy
  argument strings run as Lua code and must come from trusted configuration.
- Use `"x"` for Visual mappings. `"v"` also covers Select mode, where motion
  keys could replace selected text. Direct calls in Select mode are ignored.
- Use `:NeoscrollDisableGlobalPM`. Both older spellings still work.
- `ignored_events` now accepts events supported by `eventignorewin`.
  Invalid options fail during setup. See `:help neoscroll-options`.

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
   [Entry point](lua/neoscroll/init.lua) · [Mappings](lua/neoscroll/mappings.lua) · [Configuration](lua/neoscroll/config.lua)
2. For each relative step, the plugin measures visible rows and decides whether
   to move the viewport, the cursor, or both. If the last line is already on
   screen, for example, the cursor may still have room to move.
   [Row movement](lua/neoscroll/relative.lua) · [Window measurements](lua/neoscroll/window.lua) · [Boundary rules](lua/neoscroll/logic.lua)
3. For alignment, counted keys, native pages and jumps, Neovim can
   compute the destination. The plugin saves it, restores the starting view,
   and animates between them. Native pages share one pending view per
   window. An extension replaces the frame callback, so a queued
   callback from the old frame can safely exit. Both paths use one timer
   and release temporary editor settings when the animation ends.
   [Native destinations](lua/neoscroll/view.lua) · [Timing](lua/neoscroll/timing.lua) · [Frames](lua/neoscroll/scroll.lua) · [Editor state](lua/neoscroll/state.lua)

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
`-c 'PlenaryBustedFile lua/tests/reversal_spec.lua'`. With Plenary loaded by your
usual Neovim configuration, `just test` also runs the full suite.

- `scroll_spec.lua` checks round trips under all eight combinations of
  `stop_eof`, `respect_scrolloff`, and `cursor_scrolls_alone`.
- `frame_spec.lua` covers timing and repeated input. `screen_rows_spec.lua`
  covers wrapped and virtual rows.
- `reversal_spec.lua` controls easing progress and callback order. It compares
  the complete view, selection and `scroll` with sequential native commands.
- `center_spec.lua` checks intermediate character and wrapped-row boundaries.
- `page_spec.lua` compares mixed input with unmapped commands, including
  counts, folds and reversals. `page_ui_spec.lua` sends keys to an embedded
  Neovim UI and checks the painted rows at controlled easing values.
- `window_target_spec.lua` checks split windows, Telescope targets, and cleanup.
- `animation_spec.lua` runs `option_set.lua` in a separate Neovim process
  to exercise cancellation from option callbacks after startup.

When adding a motion test, call `require("tests.wait_for_scroll")()` before
checking the final view. This waits for the current window's animation to end.
Pass `(timeout_ms, winid)` to wait for another window.

`input_spec.lua` checks actual keypresses and buffer integrity.
`native_spec.lua` compares counted and repeated motions with unmapped Neovim.

### Reproduce a mid-animation reversal

From the checkout, run `nvim -u NONE -i NONE --cmd 'set rtp^=.'` in a
100 × 34 terminal. In a fresh buffer, run these commands.

```vim
:lua require("neoscroll").setup({ center_half_page = true, duration = function(ctx) return math.min(155, 10 * ctx.distance) end, easing = function(t) return (1 - math.cos(math.pi * t)) / 2 end })
:lua vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.tbl_map(tostring, vim.fn.range(1, 1000)))
:setlocal scroll=15
:normal! 401Gzz
:lua local input = vim.api.nvim_input; input("<C-d>"); vim.defer_fn(function() input("<C-u>") end, 70)
```

After settling, compare `:echo winsaveview()` with a fresh run of
`:normal! 401Gzz`. Try 25 and 210 ms as well. To check other sequences,
run each native key with its count followed by `zz` from the same initial
view. Compare the final view and `scroll` after all keys have run.

### Lint and benchmark

`just lint` runs StyLua 2.7.0 and Selene 0.33.0. Use `just format` to apply
formatting. CI tests Neovim 0.12.0, 0.13.0 and stable on Linux, plus stable
on Windows and macOS. The Linux nightly job is advisory.
[Test suites](lua/tests) · [CI workflow](.github/workflows/tests.yml)

Run `just benchmark` or the following command to compare focused and background
motions. Each case checks focus and destination, warms up once and reports the
median wall time of seven runs. Compare runs on the same machine. The 100 ms
cases include waiting for timers. Zero-duration cases measure synchronous work.

```sh
nvim --headless -i NONE -u NONE --cmd 'set rtp^=.' -l scripts/benchmark.lua
```

## Acknowledgements

Neoscroll was inspired by vim-smoothie and neo-smooth-scroll.nvim.
[vim-smoothie](https://github.com/psliwka/vim-smoothie)

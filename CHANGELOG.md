# Changelog

## Unreleased

### Changes for existing configurations

- Default mappings cover Normal and Visual modes. Select mode retains native
  keys. Entering Insert, Replace or Select mode cancels an active scroll.
- Counts on page, viewport and alignment keys follow native Neovim behavior.
  Direct Lua calls take an explicit `count`. Rapid relative presses accelerate
  up to 2×. Set `repeat_acceleration = 0` to disable the extra acceleration.
- Reconfiguring `mappings` removes obsolete plugin bindings. Setup validates
  settings before applying them. Event suppression uses `eventignorewin`.
- The global disable command is `:NeoscrollDisableGlobalPM`. Existing aliases
  continue to work. See [migration notes](README.md#migrating-an-existing-setup).

### New features

- Added `stop()`, `is_scrolling()`, `cursor_only` motion, `reduced_motion`,
  easing and duration callbacks, and buffer and filetype exclusions.
- Added `:checkhealth neoscroll`, mapping descriptions, a benchmark and
  automated formatting, static analysis and nightly checks.

### Fixes

- Prevented motion commands from editing selected text or moving the
  insertion point while typing. Macro playback completes motions synchronously.
- Fixed repeated alignment, large scroll margins, interrupted jumps, timing
  and hook cleanup, and background previews affecting the focused window.
- Batched background window calls and reduced idle timer wakeups.

## Earlier fork changes

- Added centered half-pages, optional counted `gg` and `G`, per-window
  animations, Telescope previews and displayed-row handling.
- Raised the minimum Neovim version to 0.12.0. For 0.8 through 0.11, pin
  [1745c99](https://github.com/abhi-k9/neoscroll.nvim/commit/1745c990dda22abdefc71f6c49c22a9be04edfb3).

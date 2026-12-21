# Changelog

## Unreleased

- Enable `native_full_page` to animate Neovim's Ctrl-f and Ctrl-b destinations
  with native page overlap and cursor placement. Historical window-height
  scrolling remains the default.
- Native full pages, centered half-pages and following alignments resolve
  in input order. Fast repeats keep the next animation frame on schedule.

- Centered half-pages now follow sequential native destinations through
  rapid direction changes. Reversing resets acceleration and keeps the
  current hook pair until the motion ends. Relative scrolling keeps its
  existing braking behavior.
- Fixed premature cancellation when a redraw corrected an intermediate
  cursor inside a multibyte character or a partially clipped wrapped row.

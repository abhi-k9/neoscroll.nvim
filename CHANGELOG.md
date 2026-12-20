# Changelog

## Unreleased

- Centered half-pages now follow sequential native destinations through
  rapid direction changes. Reversing resets acceleration and keeps the
  current hook pair until the motion ends. Relative scrolling keeps its
  existing braking behavior.
- Fixed premature cancellation when a redraw corrected an intermediate
  cursor inside a multibyte character or a partially clipped wrapped row.

# Working on ahk-gordon

## Screenshots for GUI shortcuts

Every new shortcut that opens a GUI must include a real screenshot in the root
[README](README.md) in the same change. Include the shortcut, descriptive alt text
and a short caption explaining what the user can do. Update the screenshot when the UI changes.

Capture the running AutoHotkey window on Windows 11 with sample data. Keep private
clipboard contents, paths and notifications out of the frame. Save PNGs in
[docs/screenshots](docs/screenshots/) and check the images and relative links before merging.
See [the screenshot instructions](test/running.md#recreate-the-readme-screenshots).
Keep the root guide short and put longer walkthroughs in the feature guide.

## Project layout

- Start with [main.ahk](main.ahk). Keep the update guard first and the key tables in their current order.
- Window features live in [scripts/windows](scripts/windows/) and shortcut handling in
  [scripts/shortcuts](scripts/shortcuts/). Keep [lib/clipboard-history.ahk](lib/clipboard-history.ahk)
  runnable by itself. Its raw URL is the standalone download.
- Keymap Studio reads the root key files, `lib/snap.ahk`, `lib/snap-split.ahk` and
  `scripts/<Name>.ahk` by path and format. Follow [the script contract](scripts/README.md)
  for those top-level keyboard scripts.

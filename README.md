# copy-feedback

**Instant feedback for Ctrl+C on Windows — including when nothing was copied.**

![copy-feedback tips: copied, nothing copied, terminal interrupt, clipboard updated](docs/states.png)

Ctrl+C is silent. When it works you get no confirmation, and when it fails — nothing selected, an app
swallowing the shortcut, a terminal treating it as an interrupt — you only find out when you paste the
wrong thing. So people press it twice, or three times, and still don't quite trust it.

copy-feedback shows a small tip next to your cursor after every Ctrl+C, and, more importantly, tells you
when the copy **didn't** happen.

## Features

- **Copy succeeded** → green `✓ Copied  47 chars · 3 lines` (also `3 files`, `Image`, `· unchanged` when you copied the same text again)
- **Nothing was copied** → orange `⚠ Nothing copied (no selection?)`
- **Slow copies are not false alarms** → if the clipboard changes up to 2.5 s after the orange tip (big Excel ranges, remote desktop), the tip turns green in place
- **Terminals** → `⚠ Nothing copied · Ctrl+C is interrupt in terminals`
- **Other clipboard writes** (right-click → Copy, "copy" buttons on web pages, screenshot tools, scripts) → grey `• Clipboard updated`; can be turned off from the tray menu
- **Shows up where you're looking** → next to the mouse, or under the text caret if you selected with the keyboard (Shift+arrows, Ctrl+A) in an app with a system caret (Notepad, Office, ...)
- **Stays out of the way** → never takes focus, click-through, fades out on its own, and stays silent while a fullscreen app, game or presentation is running
- Ctrl+X and Ctrl+Insert are covered too
- Tiny: about 3 MB of private memory, idle unless you copy

## How it works

1. A pass-through hotkey (`~^c`) notices the key press without blocking it, and records the clipboard
   sequence number (`GetClipboardSequenceNumber`).
2. If the clipboard changes (`OnClipboardChange`) the copy succeeded.
3. If the sequence number is still the same 500 ms later, nothing was copied. The script keeps watching
   for another 2.5 s in case the app was just slow.
4. Clipboard changes that weren't preceded by Ctrl+C are reported separately.

The caret position comes from the Win32 system caret (`GetGUIThreadInfo`). MSAA (`OBJID_CARET`) is
deliberately not used: on some Windows builds the object it returns crashes the calling process, which a
script can't recover from. Fullscreen detection uses `SHQueryUserNotificationState`, the same signal
Windows uses to hold back its own notifications.

## Install

Requires Windows 10/11.

### Option 1: run the script

1. Install [AutoHotkey v2](https://www.autohotkey.com/) (`winget install AutoHotkey.AutoHotkey`).
2. Download `copy-feedback.ahk` and double-click it. A green **H** icon appears in the tray.

### Option 2: standalone exe

Download `copy-feedback.exe` from [Releases](../../releases) and run it. No AutoHotkey needed.

### Start with Windows

Press `Win+R`, type `shell:startup`, and put a shortcut to `copy-feedback.ahk` (or the exe) in that folder.

## Settings

Right-click the tray icon:

- **Notify on other clipboard changes** — show or hide the grey tips for clipboard writes that didn't come from Ctrl+C.
- **Suspend Hotkeys** / **Pause Script** / **Exit** — standard AutoHotkey items.

Timings are constants at the top of the script:

| Constant | Default | Meaning |
|---|---|---|
| `CHECK_DELAY_MS` | 500 | How long after Ctrl+C before the copy counts as failed |
| `LATE_MS` | 2500 | How long to keep watching after a failure for a slow copy |
| `HOLD_MS_OK` | 1500 | How long the green tip stays |
| `HOLD_MS` | 1500 | How long the other tips stay |

Run with `--log` to write every tip to `copy-feedback.log` next to the script, with the position source (`@mouse` / `@caret`) and whether it was muted.

## Privacy

copy-feedback reads the clipboard only to count characters, lines or files. It never stores clipboard
contents, never shows them on screen, and has no network access. The optional `--log` file contains only
the tip text (counts), not what you copied.

Note that the character count is shown for everything, including passwords copied from a password
manager, so someone looking at your screen could see a password's length.

## Limitations

- **Elevated windows**: a script running as a normal user can't see key presses in windows running as
  administrator, so there is no feedback there unless you run copy-feedback as administrator too.
- **Late window**: within 2.5 s after an orange tip, any clipboard change counts as the late result of
  that Ctrl+C — for example a "copy" button you click right after.
- **Caret position** only works in apps that use the Win32 system caret. Chrome, Edge and Electron apps
  (VS Code, Discord, ...) don't, so there the tip always appears next to the mouse.
- Apps that remap Ctrl+C to something other than copy (some terminals, vim) may show "Nothing copied".

## Similar tools

- [ClipPing](https://github.com/kevingosse/ClipPing) flashes an overlay on the active window whenever the
  clipboard changes. It's a nice, more visual take. copy-feedback differs mainly in reporting *failed*
  copies and telling Ctrl+C apart from other clipboard writes.

## License

[MIT](LICENSE)

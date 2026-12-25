# OmniWM trial on mba13

Use macOS 26 or newer. Quit AeroSpace before switching configurations.
Homebrew cleanup uninstalls the outgoing window manager. Back up any
existing `settings.luau`, `init.luau` and `shell/shell.luau` under
`~/.config/omniwm/` before the first switch. Home Manager links these
files to the read-only Nix store, so edit them here. The [shell profile](shell.luau)
uses a single opaque Nord bar in the native menu bar's space. The first
two buttons open the Apple and active app menus. Each workspace groups
its number with its windows' app icons, followed by a separate active
window title. On the right, click the date and time just before the
input source to open the calendar. OmniWM manages macOS menu bar hiding
while running. The config targets the [0.9.5 release](https://github.com/OmniNull/OmniWM/releases/tag/v0.9.5).

On [first launch](https://omniwm.app/guides/install/), grant Accessibility
and Input Monitoring. The Darwin profile enables separate Spaces and the
login agent opens OmniWM once. Leave OmniWM's own Start at Login off.
If the app is closed after the first rebuild, open it from Applications ›
Nix Apps. OmniWM comes from nixpkgs-unstable, so its store path changes
with each version bump. If it loses either permission after an update,
grant it again.

The [Tinycast login agent](../../tools/homebrew/default.nix) starts clipboard
history at login. Leave Tinycast’s own **Launch at login** and global shortcuts
unset. In **Settings → Clipboard**, enable [Clipboard History](https://tinycast.dev/docs/features/clipboard/).
Grant Tinycast Accessibility access so Return pastes into the previous app.

## Shortcuts

Read letters as Colemak-DH. Option takes the place of Super. ⌘R opens
Tinycast globally, overriding Reload in browsers. ⌃R stays available for Atuin.

| Keys | Action |
| --- | --- |
| ⌥ H J K L or ⌥ arrows | Focus left, down, up, right |
| ⌃⌥ H J K L or ⇧⌥ H J K L | Swap tiles |
| ⌥ 1–7 | Focus workspace 1–7. Add Shift to move the window and follow it |
| ⌃⌥ ← / → or ⌥ Tab | Cycle workspaces or return to the previous one |
| ⌃⌥ ↓ / ↑ | Go to workspace 1 / 2 |
| ⇧⌥ ← / → | Move window to adjacent display |
| ⌃⇧⌥ ← / → | Move workspace to adjacent display until settings reload or restart |
| ⌥ Q / F | Close window / toggle tiled fullscreen |
| ⇧⌥ F / V | Toggle native fullscreen / floating |
| ⌃⌥ / | Toggle split. ⌥ J is reserved for focus down |
| ⇧⌥ R | Resize with H J K L or − and =. B balances. Escape or Return exits |
| ⌥ right-drag | Resize a tile |
| ⌥ X / B | Open WezTerm / Firefox |
| ⌥ R or ⌘ R | Open the Tinycast app launcher |
| ⌥ / | OmniWM command palette |
| ⇧⌥ C / ⌥ O | Tinycast clipboard history / open copied web URL in Firefox |
| ⌥ backtick | Drop down OmniWM’s embedded Ghostty terminal |

## Smoke test and rollback

1. After login, copy two different words a second apart. In a blank TextEdit
   document, press ⇧⌥C and select the older word. Return should paste it there.
2. Launch WezTerm with ⌥R and Firefox with ⌘R. Check workspaces 1 and 2, then
   open a second terminal window. Test focus, swap, split and resize on workspace 1.
3. Connect a second display. Check that Mail and Thunderbird open on 6
   on the main display and Slack and Obsidian open on 7 on the second
   display. Unplug it and check that all seven workspaces are reachable.
4. Switch keyboard layouts and try the same physical navigation keys.
   Check focus follows the mouse and keyboard focus leaves the pointer still.

To roll back, quit OmniWM, replace `custom.desktop.omniwm.enable` with
`custom.desktop.aerospace.enable` in the mba13 profile and rebuild.

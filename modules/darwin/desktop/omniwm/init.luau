--!strict
-- OmniWM reads physical ANSI key names. Translate Colemak-DH letters just
-- once so the shortcuts also work when the Russian input source is active.
local ansi: { [string]: string } = {
    B = "T", F = "E", H = "M", J = "Y", K = "N", L = "U", O = "Semicolon", R = "S", V = "B",
}
local wm = omniwm
local cmd = wm.cmd
local bind = wm.keymap.set

local function option(key: string, action: ConfigAction)
    bind("Option+" .. (ansi[key] or key), action)
end

local function shifted(key: string, action: ConfigAction)
    bind("Option+Shift+" .. (ansi[key] or key), action)
end

-- Option takes Super's role. Raycast also gets Command+R.
type Direction = "left" | "down" | "up" | "right"
local directions: { [string]: Direction } = { H = "left", J = "down", K = "up", L = "right" }
for key, direction in pairs(directions) do
    option(key, cmd.focus(direction))
    option(direction .. " Arrow", cmd.focus(direction))
    -- In Dwindle, moveColumn swaps whole tiles. move joins them into tabs.
    bind("Control+Option+" .. ansi[key], cmd.moveColumn(direction))
    shifted(key, cmd.moveColumn(direction))
end

option("Q", cmd.closeFocusedWindow())
option("F", cmd.toggleFullscreen())
shifted("F", cmd.toggleNativeFullscreen())
shifted("V", cmd.toggleFocusedWindowFloating())
-- Hyprland assigns Super+J to both focus down and toggle split.
bind("Control+Option+Slash", cmd.toggleSplit())
option("Tab", cmd.switchWorkspace("back-and-forth"))
bind("Control+Option+Left Arrow", cmd.switchWorkspace("prev"))
bind("Control+Option+Right Arrow", cmd.switchWorkspace("next"))
bind("Control+Option+Down Arrow", cmd.switchWorkspace(1))
bind("Control+Option+Up Arrow", cmd.switchWorkspace(2))

local horizontal: { Direction } = { "left", "right" }
for _, direction in ipairs(horizontal) do
    shifted(direction .. " Arrow", cmd.moveToMonitor(direction))
    bind("Control+Option+Shift+" .. direction .. " Arrow", function(ctx: ConfigContext)
        if ctx.workspace then
            wm.dispatch("workspace", "move-to-monitor", ctx.workspace, direction, { force = true })
        end
    end)
end

-- Keep the Mac resize mode. Escape or Return exits.
shifted("R", wm.keymap.mode("resize"))
local function resize(key: string, action: ConfigAction)
    bind(ansi[key] or key, action, { mode = "resize", repeatWhileHeld = true })
end
resize("H", cmd.resize("horizontal", "shrink"))
resize("L", cmd.resize("horizontal", "grow"))
resize("K", cmd.resize("vertical", "shrink"))
resize("J", cmd.resize("vertical", "grow"))
resize("Minus", cmd.resizeFocused("shrink"))
resize("Equal", cmd.resizeFocused("grow"))
resize("B", cmd.balanceSizes())
bind("Return", cmd.exitKeyboardMode(), { mode = "resize" })

option("X", wm.act.openApp("com.github.wez.wezterm"))
option("B", wm.act.openApp("org.mozilla.firefox"))
-- Reopen Raycast even when its menu bar process is already running.
local raycast = wm.act.launch({ "/usr/bin/open", "-b", "com.raycast.macos" })
option("R", raycast)
bind("Command+" .. ansi.R, raycast)
option("Slash", cmd.openCommandPalette("commands"))
option("Grave", cmd.toggleQuakeTerminal())
shifted("C", wm.act.launch({ "/usr/bin/open", "raycast://extensions/raycast/clipboard-history/clipboard-history" }))

-- Open clipboard URLs as data, without running clipboard text through a shell.
bind("Option+" .. ansi.O, function()
    wm.launch({ "/usr/bin/pbpaste" }, function(result)
        local url = string.match(result.stdout, "^%s*(https?://%S+)%s*$")
        if result.code == 0 and not result.stdoutTruncated and url and #url <= 4096 then
            local cleaned = string.gsub(url, "[.,;:!?]+$", "")
            wm.launch({ "/usr/bin/open", "-b", "org.mozilla.firefox", cleaned })
        end
    end)
end)

-- Add to OmniWM's built-in minimum-size rules. Route every new window.
local function route(workspace: string, bundles: { string }, layout: "float"?)
    for _, bundle in ipairs(bundles) do
        wm.rule({
            bundleId = bundle,
            assignToWorkspace = workspace,
            assignToWorkspaceForAllWindows = true,
            layout = layout,
        })
    end
end

route("1", {
    "com.github.wez.wezterm", "com.apple.Terminal", "com.googlecode.iterm2", "net.kovidgoyal.kitty",
    "org.alacritty", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "com.raphamorim.rio",
})
route("2", {
    "org.mozilla.firefox", "com.apple.Safari", "com.google.Chrome", "com.brave.Browser",
    "com.microsoft.edgemac", "company.thebrowser.Browser", "com.kagi.kagimacOS",
})
route("3", { "com.openai.codex", "com.openai.chat" })
route("4", { "com.tdesktop.Telegram", "ru.keepcoder.Telegram", "com.valvesoftware.steam" })
route("4", { "us.zoom.xos" }, "float")
route("5", { "com.colliderli.iina", "io.mpv" })
route("5", { "com.alicevpn.ios" }, "float")
route("6", { "com.cisco.anyconnect.gui" })
route("6", { "com.apple.systempreferences" }, "float")
route("7", { "com.tinyspeck.slackmacgap", "md.obsidian" })
-- Толк can create its Electron window before the bundle ID is available.
wm.rule({ appNameSubstring = "Толк", assignToWorkspace = "7", assignToWorkspaceForAllWindows = true })
route("8", { "com.apple.mail" })
route("9", { "org.mozilla.thunderbird" })
wm.rule({ titleRegex = "^Picture.?in.?[Pp]icture$", layout = "float" })

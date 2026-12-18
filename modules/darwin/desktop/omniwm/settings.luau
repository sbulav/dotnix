--!strict
-- Home Manager owns this file. Keep workspace IDs stable across rebuilds.
local settings: OmniWMSettings = {
    workspaces = {},
    -- Supplying hotkeys clears stock global shortcuts except undo and redo.
    -- init.luau supplies the Colemak-DH bindings.
    hotkeys = {
        { id = "undo", binding = "Unassigned" },
        { id = "redo", binding = "Unassigned" },
    },
    general = {
        defaultLayoutType = "dwindle",
        slideWorkspaceSwitches = true,
        updateChecksEnabled = false, -- Homebrew handles upgrades.
    },
    workspaceBar = {
        position = "overlappingMenuBar",
        fullWidth = true,
        hideEmptyWorkspaces = false,
        showFloatingWindows = true,
    },
    focus = {
        followsMouse = true,
        moveMouseToFocusedWindow = false,
        followsWindowToMonitor = true,
        crossesMonitorAtEdge = true,
    },
    gestures = {
        mouseResizeModifier = "option",
        workspaceSwipeAxis = "horizontal",
    },
    gaps = {
        -- Hyprland's gaps_in = 5 applies on each side of a shared edge.
        size = 10,
        outer = { left = 5, right = 5, top = 5, bottom = 5 },
        fullscreenUsesOuterGaps = true,
    },
    borders = {
        width = 2,
        gradient = {
            enabled = true,
            direction = "topLeftToBottomRight",
            -- vu-neon cyan and pink
            start = { red = 0, green = 0xe5 / 255, blue = 1, alpha = 1 },
            ["end"] = { red = 1, green = 0x2e / 255, blue = 0x88 / 255, alpha = 1 },
        },
    },
    quakeTerminal = {
        position = "top",
        heightPercent = 50,
        widthPercent = 60,
        autoHide = true,
    },
}

local main: { type: "main" } = { type = "main" }
local secondary: { type: "secondary" } = { type = "secondary" }
local workspaces = assert(settings.workspaces)
local hotkeys = assert(settings.hotkeys)
for n = 1, 10 do
    -- Mirror mz's monitor split. The extra Super+0 workspace lives on main.
    workspaces[n] = {
        id = string.format("1CFA3AC7-A0C3-42A4-B946-%012d", n),
        name = tostring(n),
        layoutType = "default",
        monitorAssignment = if n >= 7 and n <= 9 then secondary else main,
    }

    -- Action indices start at zero, workspace names start at one.
    local digit = tostring(n % 10)
    table.insert(hotkeys, { id = "switchWorkspace." .. (n - 1), binding = "Option+" .. digit })
    table.insert(hotkeys, { id = "moveToWorkspace." .. (n - 1), binding = "Option+Shift+" .. digit })
end

return settings

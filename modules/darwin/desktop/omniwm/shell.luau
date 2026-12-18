-- Use the native menu bar's space. Keep the notch clear on the MacBook.
return {
    profiles = {
        default = {
            theme = "nord",
            leading = { "apple-menu", "app-menu", "workspaces", "active-window" },
            center = {},
            trailing = {
                "clock", "input-source", "volume", "stats", "bluetooth",
                "wifi", "battery-details", "control-center", "notifications",
            },
            priority = {
                "apple-menu", "app-menu", "workspaces", "clock", "input-source", "battery-details", "control-center",
                "notifications", "volume", "wifi", "bluetooth", "stats", "active-window",
            },
            workspaceBar = {
                position = "overlappingMenuBar",
                fullWidth = true,
                fullWidthNotchMode = "splitAroundNotch",
                -- The stock widgets scale their 13-point labels relative to 32.
                height = 27,
                barFill = "background",
                transparentBackground = false,
                backgroundOpacity = 1,
                showLabels = true,
                showItemBackgrounds = true,
                showAccentHighlights = true,
            },
            widgets = {
                -- Like Noctalia, keep the number and window icons in one group.
                workspaces = { indicator = "numbers", compact = false, occupiedBackground = true },
                ["active-window"] = { display = "text_only", maxWidth = 180 },
                clock = { date = true, icon = false },
            },
        },
    },
}

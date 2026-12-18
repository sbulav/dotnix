-- Use the native menu bar's space. Keep the notch clear on the MacBook.
return {
    profiles = {
        default = {
            theme = "nord",
            leading = { "apple-menu", "app-menu", "workspaces", "active-window" },
            center = {},
            trailing = {
                "input-source", "volume", "stats", "bluetooth", "wifi",
                "battery-details", "control-center", "notifications", "clock",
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
                height = 32,
                barFill = "background",
                transparentBackground = false,
                backgroundOpacity = 1,
                showItemBackgrounds = false,
                showAccentHighlights = true,
            },
            widgets = {
                workspaces = { indicator = "numbers", compact = true },
                ["active-window"] = { display = "text_only", maxWidth = 180 },
                clock = { date = true, icon = false },
            },
        },
    },
}

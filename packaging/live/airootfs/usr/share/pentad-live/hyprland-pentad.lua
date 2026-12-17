-- Pentad session ----------------------------------------------------------------------------------------
-- Pentad live session -------------------------------------------------------------------------------
-- Pentad's key bindings (Super for search, Super+Tab overview, Alt+Tab windows, Super+/ every shortcut).
dofile("/usr/share/pentad/quickshell/defaults/hyprland-quickshell.lua")
-- Pentad and a polkit agent start with the session.
hl.on("hyprland.start", function() hl.exec_cmd("pentad start") end)
hl.on("hyprland.start", function() hl.exec_cmd("systemctl --user start hyprpolkitagent.service") end)
-- Until Pentad draws its wallpaper, show a plain background instead of Hyprland's own wallpaper and splash.
hl.config({ misc = { disable_hyprland_logo = true, disable_splash_rendering = true, force_default_wallpaper = 0 } })


-- Live session only ----------------------------------------------------------------------------------
-- The installer floats over the desktop, and a notification offers it once the session is up.
hl.window_rule({ name = "pentad-installer", match = { class = ".*calamares.*" }, float = true })
hl.on("hyprland.start", function() hl.exec_cmd("pentad-live-hint") end)

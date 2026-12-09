for _, key in ipairs({ "SUPER + SUPER_L", "SUPER + SUPER_R",
                        "Super_L", "Super_R", "Alt_L", "Alt_R",
                        "SUPER + Tab", "ALT + Tab", "ALT + SHIFT + Tab",
                        "SUPER + Space", "SUPER + V", "SUPER + Period", "SUPER + Slash",
                        "ALT + code:49", "ALT + SHIFT + code:49" }) do
    hl.unbind(key)
end
hl.layer_rule({
    name = "pentad-quickshell-motion",
    match = { namespace = "^pentad.*$" },
    no_anim = true,
    blur = false,
    blur_popups = false,
})
-- Spotlight's search capsule, results and menu are translucent: the compositor blurs what is behind
-- them, and ignore_alpha keeps the clear rest of the full-screen overlay and the soft shadows unblurred.
hl.layer_rule({
    name = "pentad-spotlight-glass",
    match = { namespace = "^pentad-spotlight$" },
    blur = true,
    ignore_alpha = 0.5,
})
-- If the lock screen crashes, the session stays locked on a solid screen; this lets
-- `pentad lock` start hyprlock to take over that lock instead of leaving only a TTY way back.
hl.config({ misc = { allow_session_lock_restore = true } })
-- These only observe the modifiers. non_consuming passes the key on to the focused
-- window too, so Alt+click and similar gestures keep working inside applications.
for key, name in pairs({ Super_L = "super-left", Super_R = "super-right",
                        Alt_L = "alt-left", Alt_R = "alt-right" }) do
    hl.bind(key, hl.dsp.global("pentad:" .. name),
        { ignore_mods = true, transparent = true, non_consuming = true })
    hl.bind(key, hl.dsp.global("pentad:" .. name),
        { ignore_mods = true, transparent = true, non_consuming = true, release = true })
end
for _, key in ipairs({ "SUPER_L", "SUPER_R" }) do
    hl.bind("SUPER + " .. key, hl.dsp.global("pentad:search-release"),
        { release = true, description = "Pentad: Search apps" })
end
hl.bind("SUPER + Space", hl.dsp.global("pentad:search"), { description = "Pentad: Search apps and files" })
hl.bind("SUPER + V", hl.dsp.global("pentad:clipboard"), { description = "Pentad: Clipboard history" })
hl.bind("SUPER + Period", hl.dsp.global("pentad:emoji"), { description = "Pentad: Emoji" })
-- Settings > Shortcuts changes these keys while Pentad runs; its descriptions ("Pentad: <action>")
-- are how it finds them again. The keybind cheatsheet lists every binding; a description written as "Group: text" puts it in that group.
hl.bind("SUPER + Slash", hl.dsp.global("pentad:cheatsheet"), { description = "Pentad: Shortcut cheatsheet" })
hl.bind("SUPER + Tab", hl.dsp.global("pentad:overview"), { description = "Pentad: Workspace overview" })
hl.bind("ALT + Tab", hl.dsp.global("pentad:window-next"), { description = "Pentad: Next window" })
hl.bind("ALT + SHIFT + Tab", hl.dsp.global("pentad:window-previous"), { description = "Pentad: Previous window" })
hl.bind("ALT + code:49", hl.dsp.global("pentad:application-next"), { description = "Pentad: Next window of the app" })
hl.bind("ALT + SHIFT + code:49", hl.dsp.global("pentad:application-previous"), { description = "Pentad: Previous window of the app" })

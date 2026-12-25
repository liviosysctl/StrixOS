-- The Hyprland configuration of Strix. modules/desktop/hyprland.nix puts it with the files it requires
-- into /etc/xdg/strix/hypr; HYPRLAND_CONFIG points here, so Hyprland never writes its own.
--
--   machine.lua   keyboard of machine.nix, strix.desktop.extraConfig  (from Nix)
--   theme.lua     window colors of the current theme  (the theme engine, /run/strix/theme)
--   bindings.lua  every key of the cheat sheet  (strix-search bindings, from shell/menu.toml)
--
-- Own settings: strix.desktop.extraConfig in machine.nix, or ~/.config/strix/hyprland.lua,
-- which is read last; Settings writes monitors.lua and keys.lua beside it. Measures and motion come from the design system StrixUI
-- (surfaces.md, motion.md).

-- The highest refresh rate of the largest size: what a screen calls preferred is often 60 Hz,
-- also on one that can do 144. Not "highrr": that takes the highest rate of any size, and some
-- screens list 800 x 600 at 60.3 Hz above their own 2560 x 1440 at 59.95 Hz
hl.monitor({ output = "", mode = "highres", position = "auto", scale = "auto" })

-- A laptop's own Full HD screen: Hyprland's "auto" takes 150 % there, which leaves 1280 x 720 and
-- makes everything large and tight. 125 % instead (1536 x 864). Other screens keep "auto", and
-- Settings > Display (monitors.lua, read last) still decides for each one.
for card = 0, 3 do
    for port = 1, 2 do
        local name = "eDP-" .. port
        local file = io.open("/sys/class/drm/card" .. card .. "-" .. name .. "/modes", "r")
        if file then
            local mode = file:read("l")
            file:close()
            if mode == "1920x1080" or mode == "1920x1200" then
                hl.monitor({ output = name, mode = "highres", position = "auto", scale = 1.25 })
            end
        end
    end
end

hl.config({
    general = {
        -- The grid of the shell: windows stand two steps of four from the screen, the bar and
        -- each other
        gaps_in = 4,
        gaps_out = 8,
        border_size = 1,
        layout = "dwindle",
        resize_on_border = true,
        -- A game that asks for it may show a picture at once instead of waiting for the screen
        allow_tearing = true,
        -- Saturnus until the theme engine has written theme.lua
        col = { active_border = "rgb(712829)", inactive_border = "rgb(2f2c28)" },
    },
    decoration = {
        -- radius-md of the design system, like the controls and the cards
        rounding = 8,
        -- No window is seen through for being out of focus: the border tells which one has it
        inactive_opacity = 1.0,
        shadow = { enabled = true, range = 22, render_power = 3, color = 0x80000000 },
        -- Smoked glass: what lies behind a translucent window is blurred, and behind what drops
        -- out of one (menus, the panels of the bar). It is darkened by half, so the glass stays
        -- dark and its text readable over a white page as well.
        -- The blur grows with how much a pixel covers (proportional, which needs the blending
        -- below): it comes and goes with the fade of a panel, and leaves its shadow a shadow.
        -- With a threshold instead (ignorealpha) the glass snapped from light to dark halfway
        -- through the fade, so there is none.
        blur = {
            enabled = true,
            size = 6,
            passes = 3,
            brightness = 0.45,
            proportional = true,
            popups = true,
            popups_ignorealpha = 0,
        },
    },
    render = { use_shader_blur_blend = true },
    animations = { enabled = true },
    dwindle = { preserve_split = true },
    input = {
        -- The number block types numbers from the start
        numlock_by_default = true,
        follow_mouse = 1,
        touchpad = { natural_scroll = true },
    },
    misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        focus_on_activate = true,
        background_color = 0x0b0a09,
        -- Adaptive sync for a window in full screen (a game, a video), where the screen can do it;
        -- Settings › Display changes it for each screen
        vrr = 2,
    },
    ecosystem = { no_update_news = true, no_donation_nag = true },
})

-- The staff type into a window with wtype (packages/assistant, desktop/keyboard.rs). Hyprland puts
-- the held keys of all keyboards together, so while Livio holds Super their letters would be
-- shortcuts. A second one that is there at the same time has a number behind its name.
for _, n in ipairs({ "", "-1", "-2", "-3", "-4" }) do
    hl.device({ name = "hl-virtual-keyboard-wtype" .. n, keybinds = false })
end

-- Everything here speaks Wayland. Without this Hyprland keeps an X server running for apps that
-- never come; a machine that needs one turns it on again in strix.desktop.extraConfig. On its
-- own and guarded, so the rest of the configuration does not depend on it.
local ok, err = pcall(hl.config, { xwayland = { enabled = false } })
if not ok then
    print("strix: xwayland: " .. tostring(err))
end

-- Motion. Windows move as in the configuration Strix grew out of: they slide in fast and
-- settle softly (wind), leave with a small swing back (win-out), and workspaces glide the same
-- way. Shell layers only fade here, in the curves of motion.md: the shell animates its own
-- surfaces.
-- On a touchpad, three fingers sideways go to the workspace beside
hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

-- Desktop 1 is workspace 1. GLaDOS's sheet Aperture is no workspace: it comes down over the
-- screen in front (Super Page Up, shell/qml/Aperture.qml). Desktop 0 left of the first desktop
-- was given up for it on 19.12.2026.
--
-- Desktop 1 is on the leftmost screen, desktop 2 on the next: Hyprland would hand the first
-- workspace to the screen it found first, which is not always the left one. At the start every
-- screen gets its number by its place from the left, as its default and on the screen.
hl.on("hyprland.start", function()
    pcall(function()
        local screens = hl.get_monitors()
        table.sort(screens, function(a, b)
            return a.x < b.x or (a.x == b.x and a.y < b.y)
        end)
        for i, screen in ipairs(screens) do
            hl.workspace_rule({ workspace = tostring(i), monitor = screen.name, default = true })
        end
        for i, screen in ipairs(screens) do
            pcall(function()
                screen:set_workspace(i)
            end)
        end
        -- The session starts on desktop 1
        hl.dispatch(hl.dsp.focus({ workspace = 1 }))
    end)
end)

hl.curve("wind", { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.0 } } })
hl.curve("win-in", { type = "bezier", points = { { 0.1, 1.0 }, { 0.1, 1.0 } } })
hl.curve("win-out", { type = "bezier", points = { { 0.3, -0.1 }, { 0, 1 } } })
hl.curve("ease-out", { type = "bezier", points = { { 0.2, 0.8 }, { 0.2, 1 } } })
hl.curve("ease-in", { type = "bezier", points = { { 0.5, 0 }, { 0.9, 0.3 } } })
hl.curve("ease-in-out", { type = "bezier", points = { { 0.65, 0 }, { 0.35, 1 } } })

hl.animation({ leaf = "windows", enabled = true, speed = 6, bezier = "wind", style = "slide" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 6, bezier = "win-in", style = "slide" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 5, bezier = "win-out", style = "slide" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 5, bezier = "wind", style = "slide" })
hl.animation({ leaf = "fade", enabled = true, speed = 10, bezier = "default" })
hl.animation({ leaf = "border", enabled = true, speed = 3.6, bezier = "ease-in-out" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 1.4, bezier = "ease-out", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.4, bezier = "ease-in", style = "fade" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 1.4, bezier = "ease-out" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.4, bezier = "ease-in" })
hl.animation({ leaf = "fadePopupsIn", enabled = true, speed = 1.4, bezier = "ease-out" })
hl.animation({ leaf = "fadePopupsOut", enabled = true, speed = 1.4, bezier = "ease-in" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 5, bezier = "wind" })
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 5, bezier = "wind", style = "slidevert" })

hl.layer_rule({
    -- Smoked glass: what lies behind the surfaces of the shell is blurred. Their clear parts stay
    -- clear, so the bar is still only its buttons on the picture (blur.proportional, above).
    name = "shell-glass",
    match = {
        namespace = "^strix-(bar|rail|dock|search|notifications|osd|clipboard|cheatsheet|switcher|theme-picker|authenticate|overview|welcome|news|staff-bar)$",
    },
    blur = true,
    blur_popups = true,
})

hl.window_rule({
    -- The system monitor of the bar (strix-monitor) floats in the middle
    name = "system-monitor",
    match = { class = "^strix\\.monitor$" },
    float = true,
    center = true,
    -- Of the screen, so btop gets its 80 columns and it still fits a small or scaled one
    size = "monitor_w*0.9 monitor_h*0.86",
})

hl.window_rule({
    -- A terminal inside a container (strix-instances, from its panel in Aperture)
    name = "instance",
    match = { class = "^strix\\.instance$" },
    float = true,
    center = true,
    size = "monitor_w*0.7 monitor_h*0.75",
})

hl.window_rule({
    -- Settings floats in the middle at the size it asks for (Settings.qml)
    name = "settings",
    match = { class = "^org\\.quickshell$", title = "^Settings$" },
    float = true,
    center = true,
})

hl.window_rule({
    -- The chat floats in the middle like Settings (chat/Chat.qml)
    name = "chat",
    match = { class = "^org\\.quickshell$", title = "^Chat$" },
    float = true,
    center = true,
})

hl.window_rule({
    -- What an app opens to ask something floats in the middle instead of taking a tile
    name = "dialogs",
    match = { modal = true },
    float = true,
    center = true,
})

hl.window_rule({
    -- Choosing a file (the portal of GTK), also for apps in a sandbox
    name = "file-chooser",
    match = { class = "^xdg-desktop-portal-gtk$" },
    float = true,
    center = true,
    size = "monitor_w*0.6 monitor_h*0.7",
})

hl.window_rule({
    -- A video taken out of the browser stays on top in the lower right corner, on every workspace
    name = "picture-in-picture",
    match = { title = "^Picture-in-Picture$" },
    float = true,
    pin = true,
    size = "monitor_w*0.25 monitor_h*0.25",
    move = "monitor_w*0.74 monitor_h*0.71",
})

hl.window_rule({
    -- Drawing on a screenshot (strix-capture annotate) is a window over the others
    name = "annotate",
    match = { class = "^com\\.gabm\\.satty$" },
    float = true,
    center = true,
    -- A small picture keeps room around it to draw in
    min_size = { 1000, 560 },
})

hl.window_rule({
    -- Apps do not maximize themselves over the tiling
    name = "suppress-maximize-events",
    match = { class = ".*" },
    suppress_event = "maximize",
})

-- Desktop 0 has keys of its own: they are bound inside the submap "aperture" (bindings.lua,
-- aperture.lua), which the shell enters while Desktop 0 is in front. Every other key, also those
-- of machine.lua, keys.lua, added-keys.lua and hyprland.lua, is bound for every submap, so it
-- works there too.
do
    local bind, define_submap, inside = hl.bind, hl.define_submap, false
    hl.define_submap = function(...)
        inside = true
        local ok, err = pcall(define_submap, ...)
        inside = false
        if not ok then
            error(err, 2)
        end
    end
    hl.bind = function(keys, action, opts)
        if not inside then
            opts = opts or {}
            if opts.submap_universal == nil then
                opts.submap_universal = true
            end
        end
        return bind(keys, action, opts)
    end
end

-- The parts. One that fails is reported and skipped; the rest still loads.
for _, part in ipairs({ "machine", "theme", "bindings" }) do
    -- read again on every reload: the theme changes while Hyprland runs
    package.loaded[part] = nil
    local ok, err = pcall(require, part)
    if not ok then
        print("strix: " .. part .. ".lua: " .. tostring(err))
    end
end

-- The person's own files in ~/.config/strix, read last: monitors.lua, input.lua, keys.lua and
-- added-keys.lua are written by Settings (Display, Input, Hotkeys: the keys of Strix changed there,
-- then the hotkeys added there), aperture.lua by the assistant (the keys it added to Desktop 0,
-- `strix-search aperture`), hyprland.lua is theirs to edit
local home = os.getenv("HOME")
if home then
    -- Less motion (Settings > Display): windows and desktops change at once. The shell tells a running
    -- Hyprland itself (Desktop.qml); hyprland.lua of the person, read after this, still decides
    local desktop = io.open(home .. "/.config/strix/desktop.json", "r")
    if desktop then
        if desktop:read("a"):find('"motion"%s*:%s*false') then
            hl.config({ animations = { enabled = false } })
        end
        desktop:close()
    end
    for _, name in ipairs({ "monitors", "input", "keys", "added-keys", "aperture", "hyprland" }) do
        local own = home .. "/.config/strix/" .. name .. ".lua"
        local file = io.open(own, "r")
        if file then
            file:close()
            local ok, err = pcall(dofile, own)
            if not ok then
                print("strix: " .. own .. ": " .. tostring(err))
            end
        end
    end
end

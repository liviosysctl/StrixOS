// Settings › Display: the screens as they stand, and for the chosen one its size, rate, scale,
// place and whether it mirrors another or is off; then the night light. SettingsMonitors reads and
// writes them; what may leave a screen black goes back by itself unless it is kept.
import QtQuick
import Quickshell.Hyprland
import Strix

SettingsPage {
    id: page

    property int at: 0
    readonly property var screen: screens.screens[Math.min(page.at, screens.screens.length - 1)] || null
    readonly property var own: page.screen ? screens.own(page.screen.name) : ({})
    readonly property var others: page.screen ? screens.lit.filter(s => s.name !== page.screen.name) : []
    readonly property var sizes: page.screen ? screens.sizes(page.screen) : []
    readonly property var rates: page.screen ? screens.rates(page.screen, screens.sizeOf(page.screen)) : []

    status: screens.lit.length === 1 && screens.lit[0].width > 0
        ? screens.lit[0].width + " × " + screens.lit[0].height + " at " + Math.round(screens.lit[0].scale * 100) + "%"
        : screens.lit.length > 1 ? screens.lit.length + " screens" : ""

    function set(change, risky) { screens.set(page.screen.name, change, !!risky) }
    function near(values, now) {
        let best = 0
        values.forEach((v, i) => { if (Math.abs(v - now) < Math.abs(values[best] - now)) best = i })
        return best
    }

    onActiveChanged: if (active) Hyprland.refreshMonitors()
    SettingsMonitors { id: screens }

    Loader {
        active: screens.trying
        visible: false
        sourceComponent: SettingsTrial { monitors: screens }
    }

    SettingsGroup {
        note: screens.lit.length > 1 ? "Pull a screen to where it stands on your desk." : ""
        SettingsScreens {
            width: parent.width
            monitors: screens
            at: Math.min(page.at, screens.screens.length - 1)
            onChosen: index => page.at = index
            onPlaced: (index, side) => {
                const name = screens.screens[index].name
                // The one it was beside gives its own place up, or both would ask for the same side
                if (screens.lit.length === 2) screens.set(screens.lit.find(s => s.name !== name).name, { place: "auto" }, false)
                screens.set(name, { place: side }, false)
            }
        }
        SettingsEmpty { visible: screens.screens.length === 0; iconName: "monitor"; title: "No screen found"; text: "Hyprland does not answer. Log out and in again." }
    }

    SettingsGroup {
        title: page.screen ? screens.called(page.screen) : ""
        visible: page.screen !== null
        note: "Hyprland may round a scale to one that divides the screen evenly."
        SettingsSwitch {
            visible: screens.screens.length > 1
            row: "screen"
            title: "Use this screen"
            text: page.others.length === 0 ? "The last one stays on" : ""
            checked: !!page.screen && !page.screen.off
            fixed: page.others.length === 0
            onToggled: on => page.set({ off: !on }, !on)
        }
        SettingsRow {
            visible: !!page.screen && !page.screen.off
            row: "scale"
            title: "Scale"
            text: "How large everything is"
            SettingsSegments {
                readonly property var scales: [1, 1.25, 1.5, 1.75, 2]
                model: scales.map(s => Math.round(s * 100) + "%")
                currentIndex: page.screen ? page.near(scales, page.own.scale || page.screen.scale) : 0
                onActivated: index => page.set({ scale: scales[index] }, true)
            }
        }
        SettingsRow {
            visible: !!page.screen && !page.screen.off && page.sizes.length > 0
            row: "resolution"
            title: "Resolution"
            SettingsChoice {
                least: 168
                model: page.sizes.map((s, i) => ({ text: s.replace("x", " × "), detail: i === 0 ? "Largest" : "" }))
                currentIndex: page.screen ? page.sizes.indexOf(screens.sizeOf(page.screen)) : -1
                placeholder: page.screen ? screens.sizeOf(page.screen).replace("x", " × ") : ""
                onActivated: index => page.set({ size: page.sizes[index], rate: screens.rates(page.screen, page.sizes[index])[0] || 0 }, true)
            }
        }
        SettingsRow {
            visible: !!page.screen && !page.screen.off && page.screen.rate > 0
            row: "rate"
            title: "Refresh rate"
            Label {
                // Nothing to choose from: what it runs at
                visible: page.rates.length < 2
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.textMuted
                text: page.screen ? Math.round(page.screen.rate) + " Hz" : ""
            }
            SettingsChoice {
                visible: page.rates.length > 1
                least: 168
                model: page.rates.map(r => Math.round(r) + " Hz")
                currentIndex: page.screen ? page.rates.findIndex(r => Math.round(r) === Math.round(page.own.rate || page.screen.rate)) : -1
                onActivated: index => page.set({ size: screens.sizeOf(page.screen), rate: page.rates[index] }, true)
            }
        }
        SettingsRow {
            visible: !!page.screen && !page.screen.off
            row: "vrr"
            title: "Adaptive sync"
            text: "The screen waits for each picture: no tearing in games"
            SettingsChoice {
                least: 168
                // Hyprland: 0 off, 2 only for a window in full screen, 1 always
                readonly property var values: [0, 2, 1]
                model: ["Off", "In full screen", "Always"]
                currentIndex: values.indexOf(page.own.vrr === undefined ? 2 : page.own.vrr)
                onActivated: index => page.set({ vrr: values[index] })
            }
        }
        SettingsRow {
            visible: !!page.screen && !page.screen.off && page.others.length > 0 && !page.own.mirror
            row: "place"
            title: "Place"
            text: "Beside the other screens"
            SettingsChoice {
                least: 168
                readonly property var places: ["auto", "auto-left", "auto-right", "auto-up", "auto-down"]
                model: ["Automatic", "Left", "Right", "Above", "Below"]
                currentIndex: Math.max(0, places.indexOf(page.own.place || "auto"))
                onActivated: index => page.set({ place: places[index] })
            }
        }
        SettingsRow {
            visible: !!page.screen && !page.screen.off && page.others.length > 0
            row: "mirror"
            title: "Mirror"
            text: "Show what another screen shows"
            SettingsChoice {
                least: 168
                model: ["Off"].concat(page.others.map(s => screens.called(s)))
                currentIndex: page.others.findIndex(s => s.name === page.own.mirror) + 1
                onActivated: index => page.set({ mirror: index === 0 ? "" : page.others[index - 1].name }, index > 0)
            }
        }
    }

    SettingsGroup {
        title: "Night"
        SettingsNight { active: page.active; whole: true }
    }
}

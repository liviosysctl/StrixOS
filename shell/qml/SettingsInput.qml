// Settings › Input: the layouts of the keyboard, the mouse and the touchpad. The choices are written
// to ~/.config/strix/input.lua (read by the Hyprland configuration of Strix) and Hyprland reloads;
// input.json beside it keeps them for this page. What is not chosen here stays as the machine has it
// (machine.nix for the layout).
import QtQuick
import Quickshell
import Quickshell.Io
import Strix
import "SettingsLayouts.js" as Layouts

SettingsPage {
    id: page

    readonly property string dir: Quickshell.env("HOME") + "/.config/strix"
    /// layouts ("ch(fr),us"), speed, flat, mouseNatural, tap, touchpadNatural, whileTyping
    property var chosen: ({})
    function value(key, fallback) { return page.chosen[key] === undefined ? fallback : page.chosen[key] }
    /// The layouts the machine starts with, while none is chosen here
    property var machine: []
    readonly property var layouts: page.value("layouts", "") ? page.chosen.layouts.split(",") : page.machine

    onActiveChanged: if (active) readMachine.running = true

    FileView {
        id: stored
        path: page.dir + "/input.json"
        printErrors: false
        // An undo in History writes it too
        watchChanges: true
        onFileChanged: { reload(); again.restart() }
        onLoaded: { try { page.chosen = JSON.parse(text()) } catch (e) { page.chosen = {} } }
        onLoadFailed: page.chosen = {}
    }
    FileView { id: lua; path: page.dir + "/input.lua"; printErrors: false }
    Process {
        id: readMachine
        command: ["sh", "-c", "hyprctl getoption input:kb_layout -j; hyprctl getoption input:kb_variant -j"]
        stdout: StdioCollector {
            onStreamFinished: {
                const said = (text.match(/"str":\s*"[^"]*"/g) || []).map(s => s.replace(/^"str":\s*"|"$/g, "").replace("[[EMPTY]]", ""))
                if (said.length === 2) page.machine = Layouts.join(said[0], said[1])
            }
        }
    }
    // Once Hyprland has read what was written
    Timer { id: again; interval: 1200; onTriggered: readMachine.running = page.active }

    function set(key, value) {
        const next = Object.assign({}, page.chosen)
        next[key] = value
        page.chosen = next
        // One call for each choice: a name this Hyprland does not know leaves the others alone
        const lines = ["-- Written by Settings › Input; change it there."]
        const put = body => lines.push("pcall(hl.config, { input = { " + body + " } })")
        if (next.layouts) {
            const codes = next.layouts.split(",")
            put("kb_layout = " + JSON.stringify(Layouts.layoutsOf(codes)) + ", kb_variant = " + JSON.stringify(Layouts.variantsOf(codes)))
            if (codes.length > 1) put("kb_options = \"grp:alt_shift_toggle\"")
        }
        if (next.speed !== undefined) put("sensitivity = " + next.speed)
        if (next.flat !== undefined) put("accel_profile = " + JSON.stringify(next.flat ? "flat" : "adaptive"))
        if (next.mouseNatural !== undefined) put("natural_scroll = " + next.mouseNatural)
        if (next.touchpadNatural !== undefined) put("touchpad = { natural_scroll = " + next.touchpadNatural + " }")
        if (next.whileTyping !== undefined) put("touchpad = { disable_while_typing = " + next.whileTyping + " }")
        if (next.tap !== undefined) {
            put("touchpad = { [\"tap-to-click\"] = " + next.tap + " }")
            put("touchpad = { tap_to_click = " + next.tap + " }")
        }
        Quickshell.execDetached(["mkdir", "-p", page.dir])
        stored.setText(JSON.stringify(next, null, 2) + "\n")
        lua.setText(lines.join("\n") + "\n")
        apply.restart()
        again.restart()
    }
    function setLayouts(list) { page.set("layouts", list.join(",")) }
    /// What takes a layout away can be taken back at once. Here, as the row that asks for it goes with it
    function change(layouts, said) {
        const before = page.value("layouts", undefined)
        page.set("layouts", layouts)
        page.say(said, () => page.set("layouts", before))
    }
    /// The layout that was moved with the keyboard: its row is made anew and takes it back
    property string kept: ""

    // After the files are written
    Timer { id: apply; interval: 300; onTriggered: Quickshell.execDetached(["hyprctl", "reload"]) }

    SettingsGroup {
        title: "Keyboard"
        note: page.layouts.length > 1 ? "Alt Shift goes from one layout to the next." : ""
        Repeater {
            model: page.layouts
            SettingsRow {
                required property string modelData
                required property int index
                row: index === 0 ? "layouts" : ""
                title: Layouts.name(modelData)
                text: index === 0 && page.layouts.length > 1 ? "First after the login" : ""
                Component.onCompleted: {
                    if (page.kept !== modelData) return
                    page.kept = ""
                    Qt.callLater(() => (up.visible ? up : drop).forceActiveFocus(Qt.TabFocusReason))
                }
                IconButton {
                    id: up
                    visible: index > 0
                    iconName: "arrow-up"
                    Accessible.name: "Move " + title + " up"
                    onClicked: {
                        page.kept = up.visualFocus ? modelData : ""
                        page.release()
                        const list = page.layouts.slice()
                        list.splice(index - 1, 0, list.splice(index, 1)[0])
                        page.setLayouts(list)
                    }
                    ToolTip { text: "Move up"; visible: up.hovered }
                }
                IconButton {
                    id: drop
                    // One has to stay
                    visible: page.layouts.length > 1
                    iconName: "x"
                    Accessible.name: "Remove " + title
                    onClicked: {
                        const rest = page.layouts.filter(l => l !== modelData)
                        if (drop.visualFocus) finder.field.forceActiveFocus(Qt.TabFocusReason)
                        else page.release()
                        page.change(rest.join(","), title + " removed")
                    }
                    ToolTip { text: "Remove"; visible: drop.hovered }
                }
            }
        }
        SettingsRow {
            row: "add-layout"
            title: "Add a layout"
            SettingsFinder {
                id: finder
                width: 280
                placeholderText: "Find a language"
                results: Layouts.find(text.trim(), page.layouts)
                none: "No layout by that name."
                onTaken: entry => { page.setLayouts(page.layouts.concat([entry.value])); clear() }
            }
        }
        SettingsRow {
            visible: !!page.value("layouts", "")
            title: "As installed"
            text: "Back to the layout this machine was set up with"
            Button {
                text: "Reset"
                onClicked: page.change(undefined, "Back to the layout of this machine")
            }
        }
        SettingsRow {
            title: "Try it"
            TextField { width: 280; placeholderText: "Type here" }
        }
    }

    SettingsGroup {
        title: "Mouse"
        SettingsRow {
            row: "speed"
            title: "Pointer speed"
            Slider {
                width: 240
                readonly property var words: ["Slowest", "Slow", "Normal", "Fast", "Fastest"]
                from: -0.6
                to: 0.6
                stepSize: 0.1
                snapMode: Slider.SnapAlways
                value: page.value("speed", 0)
                valueText: words[Math.round((value + 0.6) / 0.3)] || ""
                rightPadding: Theme.space8
                Accessible.name: "Pointer speed"
                // Written once the hand lets go: every write reloads Hyprland
                onPressedChanged: if (!pressed) keep()
                onMoved: if (!pressed) keep()
                function keep() {
                    const v = Math.round(value * 10) / 10
                    if (v !== page.value("speed", 0)) page.set("speed", v)
                }
            }
        }
        SettingsSwitch {
            row: "acceleration"
            title: "Acceleration"
            text: "A fast movement carries the pointer further"
            checked: !page.value("flat", false)
            onToggled: on => page.set("flat", !on)
        }
        SettingsSwitch {
            row: "mouse-scroll"
            title: "Natural scrolling"
            text: "The page follows the wheel, as on a phone"
            checked: page.value("mouseNatural", false)
            onToggled: on => page.set("mouseNatural", on)
        }
    }

    SettingsGroup {
        title: "Touchpad"
        SettingsSwitch {
            row: "tap"
            title: "Tap to click"
            checked: page.value("tap", true)
            onToggled: on => page.set("tap", on)
        }
        SettingsSwitch {
            row: "touchpad-scroll"
            title: "Natural scrolling"
            text: "The page follows the fingers"
            checked: page.value("touchpadNatural", true)
            onToggled: on => page.set("touchpadNatural", on)
        }
        SettingsSwitch {
            row: "typing"
            title: "Off while typing"
            checked: page.value("whileTyping", true)
            onToggled: on => page.set("whileTyping", on)
        }
    }
}

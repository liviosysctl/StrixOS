// A tool of the dock. A left click does the thing at once. A right click (or the menu key, or Shift
// F10, when the tool has the keys) opens its panel (DockPanel) or does its second thing, and the
// wheel turns what can be turned. Its Hint names it with its key, and what the right click does.
//   DockTool { iconName: "crop"; name: "Region screenshot"; hotkey: "region-screenshot"; onClicked: … }
//   DockTool { id: moon; iconName: "moon"; name: "Night light"; panel: "night"; more: "warmth and hours"; wheel: "warmer or cooler"; onTurned: by => … }
import QtQuick
import Quickshell
import Strix

Chip {
    id: root

    property string name
    /// The id of its action in shell/menu.toml: the keys that has now stand beside the name (Hotkeys)
    property string hotkey: ""
    /// What the right click is for, in a word or two; "" when it does nothing
    property string more: ""
    /// The panel the right click opens; without one it asks for `second`
    property string panel: ""
    /// What the wheel is for; "" when it does nothing
    property string wheel: ""
    /// The right click of a tool without a panel
    signal second()
    /// A step of the wheel: 1 up, -1 down
    signal turned(int by)

    readonly property string screen: QsWindow.window && QsWindow.window.screen ? QsWindow.window.screen.name : ""

    function ask() {
        if (root.panel !== "") Popups.toggle(root.panel, root.screen)
        else if (root.more !== "") root.second()
    }

    plate: false
    open: root.panel !== "" && Popups.shows(root.panel, root.screen)

    TapHandler { acceptedButtons: Qt.RightButton; onTapped: root.ask() }
    Keys.onPressed: event => {
        if (event.key !== Qt.Key_Menu && !(event.key === Qt.Key_F10 && event.modifiers & Qt.ShiftModifier)) return
        root.ask()
        event.accepted = true
    }
    WheelHandler {
        enabled: root.wheel !== ""
        // A finger on a touchpad would run through a whole album
        acceptedDevices: PointerDevice.Mouse
        property real gone: 0
        onWheel: event => {
            gone += event.angleDelta.y
            while (Math.abs(gone) >= 120) {
                const by = gone > 0 ? 1 : -1
                gone -= 120 * by
                root.turned(by)
            }
        }
    }

    Hint { of: root; text: root.name; keys: Hotkeys.of(root.hotkey); more: [root.more && "Right click: " + root.more, root.wheel && "Wheel: " + root.wheel].filter(t => t).join("\n"); side: Edges.Top }
}

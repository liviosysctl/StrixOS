// Dark or light, as a row: the service of the theme changes every colour of the desktop at once. On
// Themes and on the first page of Settings.
import QtQuick
import Strix

SettingsRow {
    id: root

    /// The theme picker of the shell
    property var picker: null
    readonly property var now: root.picker ? root.picker.state : null

    row: "variant"
    title: "Colours"
    text: root.now ? "" : "The theme service is not running. It starts at the next login."
    problem: !root.now
    SettingsSegments {
        enabled: !!root.now
        opacity: enabled ? 1 : Theme.dimDisabled
        model: [{ text: "Dark", icon: "moon" }, { text: "Light", icon: "sun" }]
        currentIndex: root.now && root.now.variant === "light" ? 1 : 0
        onActivated: index => root.picker.variant(index === 1 ? "light" : "dark")
    }
}

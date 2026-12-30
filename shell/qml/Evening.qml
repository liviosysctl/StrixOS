// The last minute before the desktop turns off, as the phone was asked in the evening (PhoneLink,
// packages/link): a card in the middle that counts down. Any key and any move of the pointer keeps
// the desktop on, so the card has nothing to press. The lock screen says the same (Lock).
import QtQuick
import Quickshell
import Quickshell.Wayland
import Strix

Scope {
    id: root

    Presence { id: presence; open: PhoneLink.turnsOffIn >= 0 && !PhoneLink.locked }

    PanelWindow {
        visible: presence.present
        WlrLayershell.namespace: "strix-evening"
        WlrLayershell.layer: WlrLayer.Overlay
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: Theme.alpha(Theme.scrim, Theme.scrim.a * presence.shown)

        Surface {
            id: card
            stage: true
            Connections {
                target: presence
                function onOpenChanged() { if (presence.open) card.engraveFrom(0.5, 0.5) }
            }
            elevation: "panel"
            opacity: presence.shown
            scale: 0.98 + 0.02 * presence.shown
            width: 380
            height: body.implicitHeight + 2 * Theme.space5
            anchors.centerIn: parent

            Column {
                id: body
                x: Theme.space5
                y: Theme.space5
                width: parent.width - 2 * Theme.space5
                spacing: Theme.space3

                // The assistant with his hat over his eyes, or where he is off the owl. Asleep it fills only the
                // lower half of its place
                StrixButler { visible: Butler.on; width: 104; ink: Theme.text; mood: "asleep"; breathes: true; running: visible && presence.present }
                Item {
                    visible: !Butler.on
                    width: 120
                    height: 36
                    Owl { width: 120; anchors.bottom: parent.bottom; mood: "asleep" }
                }
                EveningCount { width: parent.width }
            }
        }
    }
}

// Settings › Assistant: he himself at the top, as he lives, then where he is seen, what he does by himself, his keys, and
// the small display on the desk. What is set lies in ~/.config/strix/butler.json (Butler).
import QtQuick
import Strix

SettingsPage {
    id: page

    title: Butler.name
    status: Butler.on ? Butler.words : "Off"

    Item {
        width: parent.width
        height: 240
        visible: Butler.on
        // A place of its own, so that what he brings has a ground under it
        Well { anchors.fill: parent; radius: Theme.radiusLg }
        ButlerFace { id: face; anchors { fill: parent; margins: Theme.space3 } moves: page.active }
    }

    SettingsGroup {
        SettingsSwitch {
            row: "on"
            title: Butler.name + " on the desktop"
            text: "His head in the bar, his panel and his widget. The chat stays where it is"
            checked: Butler.on
            onToggled: on => Butler.set("on", on)
        }
        SettingsRow {
            visible: Butler.on
            title: "His widget"
            text: "The large one, for the desktop"
            Button {
                readonly property bool stands: DeskBoard.layout.some(e => e.type === "butler")
                text: stands ? "Arrange" : "Put him there"
                // The shelf stands on the desktop, under this window
                onClicked: { if (!stands) DeskBoard.place("butler"); else { page.settings.open = false; DeskBoard.arrange("") } }
            }
        }
    }

    SettingsGroup {
        title: "What he does by himself"
        visible: Butler.on
        note: Desktop.motion ? "" : "Less motion is on: he stands still, and shows how things are."
        SettingsSwitch {
            row: "lives"
            title: "Things of his own"
            text: "While nothing goes on he reads, has tea at four or plays chess"
            checked: Butler.lives
            onToggled: on => Butler.set("lives", on)
        }
        SettingsSwitch {
            row: "brings"
            title: "He brings what is new"
            text: "A letter for a message, a parcel for an update, cards for a question. Off, only a card in his hat says so"
            checked: Butler.brings
            onToggled: on => Butler.set("brings", on)
        }
        SettingsSwitch {
            row: "dances"
            title: "He moves to the music"
            text: ""
            checked: Butler.dances
            onToggled: on => Butler.set("dances", on)
        }
    }

    SettingsGroup {
        title: "Elsewhere"
        visible: Butler.on
        SettingsSwitch {
            row: "desk"
            title: "The display on the desk"
            text: "A small display at a USB port with his firmware on it. It hears what he does, and no names, titles or words"
            value: !Butler.desk ? "" : Butler.deskThere ? "Connected" : "Not found"
            checked: Butler.desk
            onToggled: on => Butler.set("desk", on)
        }
    }

    SettingsGroup {
        title: "The chat"
        visible: Butler.chat
        SettingsRow {
            title: "Open it"
            KeyCaps { keys: "Super A"; anchors.verticalCenter: parent ? parent.verticalCenter : undefined }
        }
        SettingsRow {
            title: "Give him something"
            text: "A file from its menu in Files, a picture from the message about it, or what the clipboard holds, with Ctrl G. A file goes into your homelab at once, and he reads it once you send it"
        }
    }
}

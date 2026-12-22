// Settings › Themes: the picture on the desktop and every other of its album, dark or light, whether
// the picture changes by itself, the clock and the lines of the terminal, and the theme repositories
// (SettingsRepos). The theme picker of the shell speaks with the theme service of the session and
// does the applying; the lines of the terminal are the one thing it has no word for.
import QtQuick
import Quickshell
import Strix
import Strix.Shell

SettingsPage {
    id: page

    readonly property var picker: page.settings ? page.settings.picker : null
    readonly property var now: page.picker ? page.picker.state : null
    /// The album that is looked at: the one on the desktop until another is chosen
    property string looked: ""
    readonly property string album: Theme.albums[page.looked] ? page.looked : Theme.album
    readonly property string god: page.now ? String(page.now.system || "").split(":")[0] : ""

    status: Theme.aboutPlate ? Theme.aboutPlate.title + ", " + Theme.aboutPlate.short : ""
    aside: Button { text: "Browse full screen"; onClicked: { page.settings.open = false; page.picker.show() } }

    onActiveChanged: {
        if (!active) return
        page.looked = ""
        if (page.picker) page.picker.refresh()
    }

    Backend { id: service; service: "theme"; onFailed: (method, message) => page.picker.error = message }

    SettingsGroup {
        title: "Picture"
        note: page.god !== "" && Theme.gods[page.god] ? "The start screen of the machine follows the colours: now " + Theme.gods[page.god].name + "." : ""
        aside: SettingsSegments {
            visible: Theme.albumOrder.length > 1
            model: Theme.albumOrder.map(a => Theme.albums[a].name)
            currentIndex: Theme.albumOrder.indexOf(page.album)
            onActivated: index => page.looked = Theme.albumOrder[index]
        }
        SettingsPlates {
            readonly property string row: "theme"
            function flash() {}
            width: parent.width
            album: page.album
            busy: !page.now || page.picker.applying
            onChosen: plate => page.picker.apply(page.album, plate)
        }
        SettingsRow {
            visible: !!page.picker && page.picker.error !== ""
            iconName: "circle-alert"
            title: "Not changed"
            text: page.picker ? page.picker.error : ""
            problem: true
        }
        SettingsVariant { picker: page.picker }
        SettingsSwitch {
            row: "keep"
            title: "Keep this picture"
            text: "Otherwise another one of the album comes every 10 minutes"
            checked: !!(page.now && page.now.keep)
            fixed: !page.now
            onToggled: on => page.picker.keep(on)
        }
    }

    SettingsGroup {
        title: "On the desktop"
        SettingsRow {
            row: "widgets"
            title: "Widgets"
            text: "Clock, weather, calendar, notes and more, each where it is wanted"
            Button {
                text: "Arrange"
                onClicked: { page.settings.open = false; Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "widgets", "arrange"]) }
            }
        }
        SettingsSwitch {
            row: "clock"
            title: "Clock"
            text: "Time and date on the picture, and what plays"
            checked: Desktop.clock
            onToggled: on => Desktop.set("clock", on)
        }
        SettingsSwitch {
            row: "effect"
            title: "Lines in the terminal"
            text: "Faint, slow lines where the terminal is empty"
            checked: !!(page.now && page.now.effect)
            fixed: !page.now
            onToggled: on => service.call("effect", { effect: on }, s => page.picker.take(s))
        }
    }

    SettingsRepos {
        width: parent.width
        active: page.active
        settings: page.settings
        page: page
    }
}

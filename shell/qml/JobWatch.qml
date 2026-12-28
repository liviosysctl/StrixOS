// Says when a job of the machine is over, whoever started it and wherever: an app that was installed
// or removed, and the update (Updater, which is here so that it lives from the start). The window
// they are started in may be closed long before. A click on the notification opens the page.
import QtQuick
import Quickshell
import "JobWords.js" as Words

Scope {
    id: root

    readonly property bool updating: Updater.busy

    /// An app by its name in nixpkgs, as people know it once it is among the programs
    function title(attr) {
        const name = attr.split(".").pop(), id = name.toLowerCase()
        const all = DesktopEntries.applications.values
        const entry = all.find(e => e.id.toLowerCase() === id) || all.find(e => e.name.toLowerCase().replace(/ /g, "-") === id)
            || all.find(e => (e.command || []).some(c => c.split("/").pop() === id))
        return entry ? entry.name : name
    }

    MachineJob {
        id: store
        name: "store"
        onOpened: Quickshell.execDetached(["uwsm", "app", "--", "strix-app", "store"].concat(store.state ? [store.state.subject] : []))
        onOver: state => {
            const words = Words.farewell(state, root.title(state.subject))
            if (words) store.say(words.title, words.text, words.urgent)
        }
    }
}

// The keys the actions of shell/menu.toml have now, for the names that show them (Hint). They come
// from the search service, which knows those changed in Settings › Hotkeys too.
// Hotkeys.of("region-screenshot") is "Print". (No braces up here: Quickshell would stop looking for
// the pragma.)
pragma Singleton
import QtQuick
import Quickshell
import Strix.Shell

Singleton {
    id: root

    /// The keys by the id of the action
    property var keys: ({})
    function of(action) {
        const keys = root.keys[action] || ""
        // The keys of a keyboard for music are called what they do: "Pause, Play" would be a riddle
        return ["Play", "Next", "Previous"].indexOf(keys) >= 0 ? keys + " key" : keys
    }

    /// They may have been changed since: whoever is about to show them asks
    function load() {
        if (!search.connected) return
        search.call("hotkeys", {}, rows => {
            const all = {}
            for (const row of rows || []) if (!row.submap && !row.scope) all[row.id] = row.keys
            root.keys = all
        })
    }

    Backend {
        id: search
        service: "search"
        onConnectedChanged: if (connected) root.load()
        onFailed: (method, message) => console.warn("Strix hotkeys: " + message)
    }
}

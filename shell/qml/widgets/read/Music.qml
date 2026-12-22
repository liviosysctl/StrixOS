// The player that counts: the one that was chosen in the dock, until another starts to play; else the
// one that plays, or the one that played last, so a pause does not throw the track away. Its window,
// and the app to start when there is none.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Wayland

Singleton {
    id: root

    property string last: ""
    readonly property var playing: Mpris.players.values.find(p => p.isPlaying) || null
    onPlayingChanged: if (playing) last = playing.dbusName
    property string chosen: ""
    readonly property var player: named(chosen) || playing || named(last) || Mpris.players.values.find(p => p.trackTitle) || null
    function named(name) { return name !== "" && Mpris.players.values.find(p => p.dbusName === name) || null }
    function choose(player) { root.chosen = player.dbusName }
    Instantiator {
        model: Mpris.players
        Connections {
            required property var modelData
            target: modelData
            function onIsPlayingChanged() { if (modelData.isPlaying && modelData.dbusName !== root.chosen) root.chosen = "" }
        }
    }

    /// The window of a player: by the name of its app, and where that has several, the one that
    /// names the track
    function windowOf(player) {
        const names = [player.desktopEntry, player.identity, player.dbusName.split(".")[3]].map(n => (n || "").toLowerCase().split(".").pop()).filter(n => n.length > 2)
        const all = ToplevelManager.toplevels.values.filter(w => {
            const app = (w.appId || "").toLowerCase().split(".").pop()
            return app.length > 2 && names.some(n => n.startsWith(app) || app.startsWith(n))
        })
        return all.find(w => player.trackTitle && (w.title || "").includes(player.trackTitle)) || all[0] || null
    }
    readonly property bool hasWindow: !!root.player && (root.player.canRaise || root.windowOf(root.player) !== null)
    /// Brings it to the front. A browser shows the tab when it is asked, but may not take the focus
    function front() {
        if (!root.player) return
        const window = root.windowOf(root.player)
        if (root.player.canRaise) root.player.raise()
        if (window) window.activate()
    }

    readonly property var app: {
        const all = DesktopEntries.applications.values.filter(e => !e.noDisplay)
        const has = (e, c) => (e.categories || []).indexOf(c) >= 0
        return all.find(e => /spotify|tidal|feishin|strawberry|amberol|elisa|rhythmbox|cider|music/i.test(e.id)) || all.find(e => has(e, "Music")) || all.find(e => has(e, "Audio") && has(e, "Player")) || null
    }
    function openApp() { if (root.app) root.app.execute() }
}

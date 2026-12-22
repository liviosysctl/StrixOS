// The player that counts: the one that plays, or the one that played last, so a pause does not throw
// the track away. And the app to start when there is none.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Mpris

Singleton {
    id: root

    property string last: ""
    readonly property var playing: Mpris.players.values.find(p => p.isPlaying) || null
    onPlayingChanged: if (playing) last = playing.dbusName
    readonly property var player: playing || Mpris.players.values.find(p => p.dbusName === root.last) || Mpris.players.values.find(p => p.trackTitle) || null

    readonly property var app: {
        const all = DesktopEntries.applications.values.filter(e => !e.noDisplay)
        const has = (e, c) => (e.categories || []).indexOf(c) >= 0
        return all.find(e => /spotify|tidal|feishin|strawberry|amberol|elisa|rhythmbox|cider|music/i.test(e.id)) || all.find(e => has(e, "Music")) || all.find(e => has(e, "Audio") && has(e, "Player")) || null
    }
    function openApp() { if (root.app) root.app.execute() }
}

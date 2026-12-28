// The sky over this place as it is now, as the shell counts it (Sky.qml of StrixOS): where the sun and the moon stand
// in the picture of the desktop. All that is lit takes its light from here: Theme.sky.
// GIT_AT=2026-12-26T13:00 sets another hour, to look at the window at noon or at dusk.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Strix
import "GitHeaven.js" as Heaven

Singleton {
    id: root

    readonly property string fixed: Quickshell.env("GIT_AT") || ""
    readonly property date moment: root.fixed !== "" ? new Date(root.fixed) : minute.date
    /// As far east as the hours say, until the table of the zones is read
    property var here: ({ lat: 45, lon: -new Date().getTimezoneOffset() / 4 })
    property string zone: ""
    readonly property var now: Heaven.heaven(root.moment.getTime(), root.here.lat, root.here.lon)

    property var views: ({})
    readonly property url folder: Theme.wallpapers + "../Skies/"
    function view(picture) {
        const name = picture.toString().replace(/^.*\//, "").replace(/\.jpg$/, "")
        const view = root.views[name]
        return view && view.sky ? Object.assign({ name: name }, view) : null
    }
    function seen(view) { return Heaven.inPicture(root.now, root.here.lat, view) }

    readonly property var overDesktop: root.seen(root.view(Theme.wallpaper()))
    onOverDesktopChanged: Theme.sky = root.overDesktop
    Component.onCompleted: Theme.sky = root.overDesktop

    SystemClock { id: minute; precision: SystemClock.Minutes }
    FileView {
        path: root.folder.toString().replace("file://", "") + "index.json"
        blockLoading: true
        printErrors: false
        onLoaded: root.views = JSON.parse(text())
    }
    Process {
        running: true
        command: ["readlink", "/etc/localtime"]
        stdout: StdioCollector { onStreamFinished: { root.zone = text.trim().replace(/^.*zoneinfo\//, ""); table.path = "/etc/zoneinfo/zone.tab" } }
    }
    FileView {
        id: table
        printErrors: false
        onLoaded: {
            const line = text().split("\n").find(l => l.split("\t")[2] === root.zone)
            const m = line ? /^([+-]\d+)([+-]\d+)$/.exec(line.split("\t")[1]) : null
            if (!m) return
            const degrees = t => { const d = t.slice(1), w = d.length % 2 ? 3 : 2; return (t[0] === "-" ? -1 : 1) * (Number(d.slice(0, w)) + Number(d.slice(w, w + 2)) / 60) }
            root.here = { lat: degrees(m[1]), lon: degrees(m[2]) }
        }
    }
}

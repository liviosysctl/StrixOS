// The sky over this place, as it is now: where the sun and the moon stand, counted anew with every
// minute (heaven.js). The plate on the desktop shows them (SkyPlate), and all that lies on it takes
// its light from there: Theme.sky, which Lit and its relatives in StrixUI read. The place is that of
// the time zone; nothing is asked over the network.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Strix
import qs.widgets.read
import "heaven.js" as Heaven

Singleton {
    id: root

    /// Before the table of the zones is read, and for a zone without a place: as far east as its hours say
    readonly property var here: Zones.place(Zones.here) || ({ lat: 45, lon: -new Date().getTimezoneOffset() / 4 })
    readonly property var now: Heaven.heaven(minute.date.getTime(), here.lat, here.lon)

    /// What one sees of the sky on every plate, by the name of its file (Skies/index.json of StrixUI)
    property var views: ({})
    readonly property url folder: Theme.wallpapers + "../Skies/"
    /// The view of a picture: { name, horizon, shore, … }; null where it shows no sky
    function view(picture) {
        const name = picture.toString().replace(/^.*\//, "").replace(/\.jpg$/, "")
        const view = root.views[name]
        return view && view.sky ? Object.assign({ name: name }, view) : null
    }
    /// The sun and the moon with their places in a picture
    function seen(view) { return Heaven.inPicture(root.now, root.here.lat, view) }

    /// The light on everything comes from where they stand in the plate of the desktop
    readonly property var overDesktop: root.seen(root.view(Theme.wallpaper()))
    onOverDesktopChanged: Theme.sky = root.overDesktop
    Component.onCompleted: Theme.sky = root.overDesktop

    SystemClock { id: minute; precision: SystemClock.Minutes }
    property Use zones: Use { of: Zones }
    // Read before the first picture, so none is decoded for nothing
    FileView {
        path: root.folder.toString().replace("file://", "") + "index.json"
        blockLoading: true
        printErrors: false
        onLoaded: root.views = JSON.parse(text())
    }
}

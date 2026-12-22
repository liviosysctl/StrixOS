// One of the drawings of the distro in the colours of a theme (packages/logo): `piece` is the end
// of its file name, "" for the mark, "-word", "-side" and so on. It is decoded at the size it is
// shown, beside everything else, so nothing waits for it: until it is there, or if it is missing,
// its place stays empty. What has something else to show meanwhile asks `there`.
import QtQuick
import Quickshell
import Strix

Image {
    id: root

    property string piece
    /// The folder of the pictures
    property string dir: Quickshell.env("STRIX_LOGOS") || ""
    property string theme: Theme.current
    property string variant: Theme.variant
    /// Not shown at all just now: no picture is held
    property bool needed: true
    /// There is something to be seen. While a new theme is read the picture of the old one stays
    property bool there: false
    onStatusChanged: if (root.status !== Image.Loading) root.there = root.status === Image.Ready

    source: root.needed && root.dir ? "file://" + root.dir + "/" + root.theme + "-" + root.variant + root.piece + ".png" : ""
    sourceSize: Qt.size(Math.ceil(root.width * Screen.devicePixelRatio), Math.ceil(root.height * Screen.devicePixelRatio))
    asynchronous: true
    retainWhileLoading: root.needed
}

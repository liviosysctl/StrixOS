// Contours of the design system, the map without a name on a page with nothing on it, and over its
// words the owl turned into the sign of what would be here. The owl comes first and turns once it is
// seen, each time the page is empty again.
//   EmptyMap { sign: "search"; title: "Nothing matches"; text: "Another word finds it." }
import QtQuick
import Strix

Contours {
    id: root

    /// A name StrixMark knows, or "" for a map without it
    property string sign

    Loader {
        active: root.sign !== "" && root.visible
        anchors.horizontalCenter: parent.horizontalCenter
        // Over the words, which begin at half of the height
        y: Math.max(Theme.space2, 0.3 * root.height - height / 2)
        sourceComponent: StrixMark { width: 64; height: 64; ink: Theme.text; sign: root.sign; arrive: true }
    }
}

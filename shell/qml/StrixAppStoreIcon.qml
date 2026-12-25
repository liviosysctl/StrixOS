// The picture of an app: its own from the icon theme, and a plain parcel where the theme has none.
import QtQuick
import Quickshell
import Strix

Item {
    id: root

    required property var app
    property int size: 28

    readonly property string found: {
        const entry = app.state ? StrixAppStoreShelf.entry(app) : null
        for (const name of [entry ? entry.icon : "", app.name]) {
            const path = name ? Quickshell.iconPath(name, true) : ""
            if (path !== "") return path
        }
        return ""
    }

    width: size
    height: size
    Accessible.ignored: true
    Image {
        anchors.fill: parent
        visible: status === Image.Ready
        source: root.found
        sourceSize: Qt.size(root.size * 2, root.size * 2)
        asynchronous: true
        fillMode: Image.PreserveAspectFit
    }
    Icon { visible: root.found === ""; anchors.centerIn: parent; name: "package"; size: Math.round(root.size * 0.7); color: Theme.textFaint }
}

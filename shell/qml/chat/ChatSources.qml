// Where an answer from the web comes from: the pages, by their titles, with the place at the right.
import QtQuick
import Quickshell
import Strix

Column {
    id: root

    /// [{ title, url }]
    property var sources: []
    function host(url) { const m = String(url).match(/^https?:\/\/(?:www\.)?([^/:]+)/); return m ? m[1] : "" }

    Repeater {
        model: root.sources
        ListRow {
            id: row
            required property var modelData
            width: root.width
            iconName: "globe"
            text: row.modelData.title || row.modelData.url
            detail: root.host(row.modelData.url)
            onClicked: Quickshell.execDetached(["xdg-open", row.modelData.url])
        }
    }
}

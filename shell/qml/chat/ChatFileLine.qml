// A file in a talk or a project: its symbol, its name, and which version it is at.
import QtQuick
import Strix

ListRow {
    id: root
    /// { name, note }
    required property var file
    property bool chosen: false
    selected: chosen
    iconName: file.image ? "image" : "file-text"
    text: file.name
    detail: file.note || ""
}

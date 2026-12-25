// A file in a talk or a project: its symbol, its name, and at the right what one asks about it, the
// version or the day. Pressed it opens beside the talk.
import Strix

ListRow {
    id: root

    /// { name, type }
    required property var file
    iconName: /^image\//.test(root.file.type || "") || /\.(png|jpe?g|webp|gif|svg)$/i.test(root.file.name) ? "image" : /^video\//.test(root.file.type || "") ? "video" : "file-text"
    text: root.file.name
    detail: (root.file.versions || 1) > 1 ? root.file.versions + " versions" : ""
}

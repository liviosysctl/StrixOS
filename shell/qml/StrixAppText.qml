// A short text in Markdown as it is read: a note, what a ticket is about (StrixAppBlock has one
// block; a page of the docs is a list of them, StrixAppDocs).
//   StrixAppText { width: 400; source: item.body; onFollowed: link => app.follow(link) }
import QtQuick
import "StrixAppMarkdown.js" as Markdown

Column {
    id: root

    property string source
    property string repo
    property string path
    signal followed(string link)

    Repeater {
        model: Markdown.blocks(root.source)
        StrixAppBlock {
            required property var modelData
            required property int index
            width: root.width
            block: modelData
            first: index === 0
            repo: root.repo
            path: root.path
            onFollowed: link => root.followed(link)
        }
    }
}

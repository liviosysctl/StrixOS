// The page of a file as it is read, with the passages that have a remark.
import QtQuick
import Strix
import ".."

Item {
    id: root

    required property var app
    property string source
    property bool plain: false
    /// { id, name, project }
    required property var file
    readonly property alias text: words
    property var marks: []
    function gather() {
        const out = [], all = root.app.target ? root.app.target.remarks : null
        for (let i = 0; all && i < all.count; i++) { const r = all.get(i); if (r.name === root.file.name && r.file === (root.file.id || 0)) out.push({ key: r.key, quote: r.quote, nth: r.nth }) }
        root.marks = out
    }
    Component.onCompleted: root.gather()
    Connections { target: root.app.target ? root.app.target.remarks : null; function onCountChanged() { root.gather() } }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: words.y + words.implicitHeight + Theme.space6
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ChatText {
            id: words
            y: Theme.space2
            width: Math.min(flick.width - Theme.space5, 680)
            source: root.source
            plain: root.plain
            page: true
            marks: root.marks
            onPicked: mark.placed()
            onPicking: mark.visible = false
            onFollowed: link => root.app.follow(link)
        }
        Rectangle {
            id: mark
            visible: false
            function placed() { const p = words.mapToItem(flick.contentItem, words.end()); x = Math.max(0, Math.min(flick.width - width - Theme.space4, p.x - Theme.space3)); y = p.y + Theme.space1; visible = words.picker.some }
            width: go.width + 2
            height: Theme.control + 2
            radius: Theme.radiusMd + 1
            color: Theme.surfaceRaised
            border { width: Theme.lineHair; color: Theme.borderStrong }
            Button { id: go; x: 1; y: 1; variant: "quiet"; focusPolicy: Qt.NoFocus; iconName: "message-square"; text: "Remark"; onClicked: { mark.visible = false; root.app.window.remark() } }
            Connections { target: words.picker; function onSomeChanged() { if (!words.picker.some) mark.visible = false } }
        }
    }
    FadeEdge { flick: flick }
    SettingsScroll { anchors { right: parent.right; rightMargin: 2 } flick: flick; lit: flick.moving || over.hovered }
    HoverHandler { id: over }
}

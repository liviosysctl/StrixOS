// What is marked in the clipboard history, as large as there is room: a picture, a text with its
// lines, a colour with its values, an address with its host. Under it what can be done with it, each
// with its key; Clipboard has the keys.
//   ClipPreview { entry: root.marked; store: store; onDone: action => root.act(action) }
import QtQuick
import Quickshell
import Strix

Item {
    id: root

    /// The entry, or null, and where its picture and its text come from (ClipStore)
    property var entry: null
    required property var store
    /// "open", "draw", "read", "save", "line", "ask" or "pin" was pressed
    signal done(string action)
    /// One of the values of a colour was pressed
    signal value(string text)

    readonly property string kind: entry ? entry.kind : ""
    /// The whole text once it is there, until then what the row has of it
    readonly property var whole: store.whole && entry && store.whole.ref === entry.ref ? store.whole : null
    readonly property string words: whole ? whole.text : entry ? entry.text : ""

    /// The address to open: the entry itself, or the first one in its text
    readonly property string link: {
        if (kind === "link") return /^www\./.test(entry.text) ? "https://" + entry.text : entry.text
        if (kind !== "text") return ""
        const found = /\bhttps?:\/\/[^\s<>"'`)\]}]+/i.exec(words)
        return found ? found[0].replace(/[.,;:!?]+$/, "") : ""
    }
    readonly property string host: {
        const m = /^[a-z][a-z0-9+.-]*:\/\/(?:[^@\/]*@)?([^\/:?#]+)/i.exec(link)
        return m ? m[1] : link.replace(/^mailto:/, "").replace(/\?.*$/, "")
    }
    readonly property bool broken: whole !== null && whole.lines > 1

    /// What can be done with it, in this order: { id, icon, text, keys }
    readonly property var actions: {
        if (!entry) return []
        const all = []
        if (kind === "picture") all.push(
            { id: "draw", icon: "pencil", text: "Draw", keys: "Ctrl D" },
            { id: "read", icon: "type", text: "Copy its text", keys: "Ctrl T" },
            { id: "save", icon: "download", text: "Save", keys: "Ctrl S" })
        if (link !== "") all.push({ id: "open", icon: "arrow-up-right", text: kind === "link" || host.length > 30 ? "Open" : "Open " + host, keys: "Ctrl O" })
        if (kind === "text" && broken) all.push({ id: "line", icon: "minus", text: "Copy as one line", keys: "Shift Enter" })
        // Of a very long text only the beginning is here, and half of it he does not get
        if (Butler.on && Butler.chat && (kind === "picture" || (kind === "text" || kind === "link") && whole !== null && !whole.cut && Butler.fits(whole.text))) all.push({ id: "ask", icon: "top-hat", text: "Give to " + Butler.name, keys: "Ctrl G" })
        all.push({ id: "pin", icon: "pin", text: entry.pinned ? "Unpin" : "Pin", keys: "Ctrl P" })
        return all
    }
    function can(action) { return root.actions.some(a => a.id === action) }

    /// A page of the text further, or back
    function turn(by) {
        const most = Math.max(0, page.contentHeight - page.height)
        page.contentY = Math.max(0, Math.min(most, page.contentY + by * (page.height - Theme.space5)))
    }

    function count(n, one) { return n.toLocaleString(Qt.locale("en"), "f", 0) + " " + one + (n === 1 ? "" : "s") }
    readonly property string facts: {
        if (!entry) return ""
        if (entry.kind === "picture") return entry.width + " × " + entry.height + ", " + entry.size + ", " + entry.format.toUpperCase()
        if (kind === "link") return /^http:/i.test(link) ? "Not encrypted" : ""
        if (kind !== "text" || !whole) return ""
        return (whole.lines > 1 ? count(whole.lines, "line") + ", " : "") + count(whole.characters, "character")
            + (whole.cut ? ", the first " + words.length.toLocaleString(Qt.locale("en"), "f", 0) + " are shown" : "")
    }

    /// "rgb(200, 16, 46)" and "hsl(351, 85%, 42%)" of a "#rrggbb"
    readonly property var values: {
        if (kind !== "colour") return []
        const n = i => parseInt(entry.colour.slice(i, i + 2), 16), r = n(1), g = n(3), b = n(5)
        const most = Math.max(r, g, b) / 255, least = Math.min(r, g, b) / 255, d = most - least, l = (most + least) / 2
        const s = d === 0 ? 0 : d / (1 - Math.abs(2 * l - 1))
        const h = d === 0 ? 0 : most === r / 255 ? ((g - b) / 255 / d + 6) % 6 : most === g / 255 ? (b - r) / 255 / d + 2 : (r - g) / 255 / d + 4
        return [
            { name: "HEX", text: entry.colour },
            { name: "RGB", text: "rgb(" + r + ", " + g + ", " + b + ")" },
            { name: "HSL", text: "hsl(" + Math.round(60 * h) % 360 + ", " + Math.round(100 * s) + "%, " + Math.round(100 * l) + "%)" }
        ]
    }

    onEntryChanged: {
        page.contentY = 0
        if (!entry) return
        // `kind` may still be the one of the entry before
        if (entry.kind === "picture") store.want(entry)
        else store.read(entry)
    }

    // On the plate of the history itself, a hair line beside the list
    Rectangle { width: Theme.lineHair; height: parent.height; color: Theme.border }
    Item {
        id: plate
        x: Theme.space2
        width: parent.width - x
        height: parent.height - foot.height - Theme.space2

        Image {
            visible: root.kind === "picture"
            anchors { fill: parent; margins: Theme.space2 }
            source: root.kind === "picture" ? root.store.source(root.entry) : ""
            // Never larger than it is
            fillMode: root.entry && root.entry.width <= width && root.entry.height <= height ? Image.Pad : Image.PreserveAspectFit
            sourceSize: root.entry && (root.entry.width > width || root.entry.height > height) ? Qt.size(width, height) : undefined
            asynchronous: true
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
        }

        Column {
            visible: root.kind === "link"
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Theme.space4 }
            spacing: Theme.space2
            Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; textStyle: "title"; elide: Text.ElideMiddle; textFormat: Text.PlainText; text: root.host }
            Label {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                textStyle: "code"
                color: Theme.textMuted
                textFormat: Text.PlainText
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 8
                elide: Text.ElideRight
                text: root.kind === "link" ? root.words.trim() : ""
            }
        }

        Rectangle {
            visible: root.kind === "colour"
            anchors { fill: parent; margins: Theme.space2; bottomMargin: Theme.space2 + figures.height + Theme.space2 }
            radius: Theme.radiusSm
            color: root.kind === "colour" ? root.entry.colour : "transparent"
            border { width: Theme.lineHair; color: Theme.borderStrong }
        }
        Column {
            id: figures
            visible: root.kind === "colour"
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.space2 }
            Repeater {
                model: root.values
                ListRow {
                    required property var modelData
                    width: figures.width
                    focusPolicy: Qt.NoFocus
                    text: modelData.text
                    detail: modelData.name
                    onClicked: root.value(modelData.text)
                }
            }
        }

        Flickable {
            id: page
            visible: root.kind === "text"
            anchors { fill: parent; margins: Theme.space2; topMargin: Theme.space1 }
            contentHeight: prose.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Label {
                id: prose
                width: page.width
                textStyle: root.entry && kinds.looksLikeCode(root.entry.text) ? "code" : "body"
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                text: root.kind === "text" ? root.words.replace(/\s+$/, "") : ""
            }
        }
        FadeEdge { flick: page }
        ClipKinds { id: kinds }
    }

    Column {
        id: foot
        anchors.bottom: parent.bottom
        x: Theme.space2
        width: parent.width - x
        spacing: 0
        Label {
            // A text gets its figures a moment later: the line waits for them, so nothing moves
            visible: root.kind === "picture" || root.kind === "text" || text !== ""
            x: Theme.space2
            width: parent.width - 2 * x
            height: Theme.control - Theme.space1
            verticalAlignment: Text.AlignVCenter
            textStyle: "caption"
            color: Theme.textMuted
            elide: Text.ElideRight
            text: root.facts
        }
        Flow {
            width: parent.width
            spacing: Theme.space1
            Repeater {
                model: root.actions
                Button {
                    id: action
                    required property var modelData
                    variant: "quiet"
                    // The keys stay with the field
                    focusPolicy: Qt.NoFocus
                    iconName: modelData.icon
                    text: modelData.text
                    leftPadding: Theme.space2
                    rightPadding: caps.width + 2 * Theme.space2
                    KeyCaps { id: caps; keys: action.modelData.keys; anchors { right: parent.right; rightMargin: Theme.space2; verticalCenter: parent.verticalCenter } }
                    onClicked: root.done(modelData.id)
                }
            }
        }
    }
}

// One result of Search in one line, as SearchHit in StrixUI draws it, with two differences. An app
// shows its own icon, by which one finds it before reading its name, and at the right stands something
// of its own: what an app or a command does, where a setting is. "Apps" beside every app said nothing.
//   SearchRow { hit: modelData; selected: index === root.selected; glide: true; onClicked: root.activate(hit) }
import QtQuick
import QtQuick.Templates as T
import Quickshell
import Strix

T.ItemDelegate {
    id: root

    // The arrows of the field choose the row, Tab stays in the field
    focusPolicy: Qt.NoFocus

    /// The result as the search service gives it: kind, title, hits, path, detail, icon, keys, value, enter
    required property var hit
    property bool selected: false
    /// The selected look comes from a Glide that moves between the rows
    property bool glide: false
    /// Where its words begin
    property real edge: 20

    readonly property bool lit: root.hovered || root.selected
    readonly property bool command: root.hit.kind === "command"
    /// The icon of an app from the icon theme, "" where the theme has none by that name
    readonly property string picture: root.hit.kind === "app" && root.hit.icon ? Quickshell.iconPath(root.hit.icon, true) : ""
    /// What stands for a result without a symbol of its own, by its kind
    readonly property var symbols: ({ app: "app-window", setting: "sliders-horizontal", command: "square-terminal", file: "file" })
    readonly property string symbol: root.hit.kind !== "app" && Icons.path(root.hit.icon || "") ? root.hit.icon : root.symbols[root.hit.kind] || "chevron-right"

    /// An action of an app names the app, a setting its page; an app or a command says what it does
    readonly property string about: {
        const path = root.hit.path || []
        if (root.hit.kind === "app") return path.length > 1 ? path.slice(1).join("  ›  ") : root.hit.detail || ""
        return root.command && root.hit.detail ? root.hit.detail : path.join("  ›  ")
    }

    function marked(text, hits) {
        const safe = s => s.replace(/&/g, "&amp;").replace(/</g, "&lt;")
        let out = ""
        for (let i = 0; i < text.length; i++) out += hits.indexOf(i) >= 0 ? "<b>" + safe(text[i]) + "</b>" : safe(text[i])
        return out
    }

    // The hand over what can be pressed, as on every clickable part of the shell
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    implicitWidth: 552
    implicitHeight: 46
    leftPadding: root.edge
    rightPadding: root.edge
    hoverEnabled: true
    text: root.hit.title
    // The chosen result shows its keys being pressed
    onSelectedChanged: if (selected) caps.strike()

    // The picture, the name, and at the right where it stands or what it does, and its keys
    contentItem: Item {
        Loader {
            id: sign
            width: Theme.icon
            height: width
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: root.picture !== "" ? appIcon : symbolIcon
        }
        Label {
            id: name
            anchors { left: sign.right; leftMargin: Theme.space3 + 2; verticalCenter: parent.verticalCenter }
            width: Math.min(implicitWidth, parent.width - x - (tail.width > 0 ? tail.width + Theme.space3 : 0))
            textFormat: Text.StyledText
            textStyle: "value"
            // One finds it by its name: that stands a little larger than what is said about it
            font.pixelSize: Theme.styles.value.pixelSize + 1
            text: (root.command ? "<font color='" + Theme.accentText + "'>$ </font>" : "") + root.marked(root.text, root.hit.hits || [])
            color: root.lit ? Theme.text : Theme.alpha(Theme.text, 0.86)
            elide: Text.ElideRight
        }
        Label {
            anchors { left: name.right; leftMargin: Theme.space5; right: tail.left; rightMargin: tail.width > 0 ? Theme.space4 : 0; verticalCenter: parent.verticalCenter }
            horizontalAlignment: Text.AlignRight
            text: root.about
            textStyle: "caption"
            color: root.lit ? Theme.textMuted : Theme.alpha(Theme.textMuted, 0.75)
            elide: Text.ElideRight
        }
        Row {
            id: tail
            spacing: Theme.space2
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            Label {
                // An app with actions: Enter starts it, Tab goes in
                visible: root.selected && root.hit.enter === true
                text: root.hit.kind === "app" ? "Tab ›" : "›"
                textStyle: "caption"
                color: Theme.textMuted
                anchors.verticalCenter: parent.verticalCenter
            }
            KeyCaps { id: caps; keys: root.hit.keys || root.hit.value || ""; ink: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
        }
    }

    Component {
        id: appIcon
        Image {
            source: root.picture
            // The pictures of apps carry air around them, the symbols none
            anchors { fill: parent; margins: -3 }
            sourceSize: Qt.size(48, 48)
            fillMode: Image.PreserveAspectFit
        }
    }
    Component {
        id: symbolIcon
        Item {
            Icon { anchors.centerIn: parent; name: root.symbol; hovered: root.lit; color: root.lit ? Theme.text : Theme.textMuted }
        }
    }

    leftInset: Theme.space2
    rightInset: Theme.space2
    background: Rectangle {
        radius: Theme.radiusMd
        color: root.selected && !root.glide ? Theme.chosen : root.hovered && !root.selected ? Theme.rowOver : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.durFast } }
        // A press nearby runs past it
        Echo { radius: parent.radius }
    }
}

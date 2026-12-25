// One result of Search, as SearchHit in StrixUI draws it, with two differences. An app shows its own
// icon, by which one finds it before reading its name, and the second line says something of its own:
// what an app or a command does, where a setting stands. "Apps" under every app said nothing.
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
    implicitHeight: Theme.control + Theme.space3
    // The icon stands in the middle of the column of the symbols, which is that of the field above
    leftPadding: Theme.space2 - (Theme.space5 - Theme.icon) / 2
    rightPadding: Theme.space2
    hoverEnabled: true
    text: root.hit.title
    // The chosen result shows its keys being pressed
    onSelectedChanged: if (selected) caps.strike()

    contentItem: Row {
        spacing: Theme.space1
        Loader {
            id: sign
            width: Theme.space5
            height: Theme.space5
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: root.picture !== "" ? appIcon : symbolIcon
        }
        Column {
            width: parent.width - sign.width - tail.width - 2 * parent.spacing
            anchors.verticalCenter: parent.verticalCenter
            Label {
                width: parent.width
                textFormat: Text.StyledText
                text: (root.command ? "<font color='" + Theme.accentText + "'>$ </font>" : "") + root.marked(root.text, root.hit.hits || [])
                color: root.command || root.lit ? Theme.text : Theme.textMuted
                elide: Text.ElideRight
            }
            Label {
                visible: text !== ""
                width: parent.width
                text: root.about
                textStyle: "caption"
                color: Theme.textMuted
                elide: Text.ElideRight
            }
        }
        Row {
            id: tail
            spacing: Theme.space2
            anchors.verticalCenter: parent.verticalCenter
            Label {
                // An app with actions: Enter starts it, Tab goes in
                visible: root.selected && root.hit.enter === true
                text: root.hit.kind === "app" ? "Tab ›" : "›"
                textStyle: "micro"
                color: Theme.textMuted
                anchors.verticalCenter: parent.verticalCenter
            }
            KeyCaps { id: caps; keys: root.hit.keys || root.hit.value || ""; ink: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
        }
    }

    Component {
        id: appIcon
        Image {
            source: root.picture
            sourceSize: Qt.size(Theme.space5 * Screen.devicePixelRatio, Theme.space5 * Screen.devicePixelRatio)
            fillMode: Image.PreserveAspectFit
        }
    }
    Component {
        id: symbolIcon
        Item {
            Icon { anchors.centerIn: parent; name: root.symbol; hovered: root.lit; color: root.lit ? Theme.text : Theme.textMuted }
        }
    }

    background: Rectangle {
        radius: Theme.radiusMd
        color: root.hovered && !(root.glide && root.selected) || root.selected && !root.glide ? Theme.surfaceRaised : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.durFast } }
        // A press nearby runs past it
        Echo { radius: parent.radius }
    }
}

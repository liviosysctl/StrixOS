// A page with nothing on it yet: a map without a name in the light of the hour, what is so, how it goes on
// and the one thing to do. In a list that has rows around it: SettingsEmpty.
//   SettingsBlank { title: "No phone paired"; text: "..."; action: "Pair a phone"; effect: "orbit"; onTriggered: ... }
import QtQuick
import Strix

Column {
    id: root

    property string title
    property string text
    property string action
    /// What comes of the button, under it
    property string note
    /// How its button answers (Button of StrixUI)
    property string effect
    /// The rows that would stand here: who comes for one of them finds this instead
    property var standsFor: []
    signal triggered()

    /// It is all there is on the page: it needs no light to be found
    function flash() {}

    width: parent ? parent.width : implicitWidth
    // The map goes from one edge of what scrolls to the other, over the measure of the rows
    readonly property Item pane: {
        let p = root.parent
        while (p && p.contentHeight === undefined) p = p.parent
        return p
    }
    Contours {
        x: (root.width - width) / 2
        width: root.pane ? root.pane.width : root.width
        height: 200
        title: root.title
    }
    // Under the lines, not in them: it is there to be read
    Label {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width, 480)
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        color: Theme.textMuted
        text: root.text
    }
    Item { visible: root.action !== ""; width: 1; height: Theme.space5 }
    Button {
        visible: root.action !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        effect: root.effect
        text: root.action
        onClicked: root.triggered()
    }
    Label {
        visible: root.note !== ""
        width: parent.width
        topPadding: Theme.space3
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        textStyle: "caption"
        color: Theme.textMuted
        text: root.note
    }
}

// What stands in the window before there is anything to show: that the assistant does not run, that
// one is signed out, that the lists are being read or could not be.
import QtQuick
import Strix

Item {
    id: root

    required property var app
    readonly property var store: root.app.store
    readonly property bool signing: root.store.login !== null && !!root.store.login.code

    ChatWait { anchors.fill: parent; visible: root.store.place === "asking" || root.store.place === "here" && !root.store.fresh; text: "The chats are being read"; trouble: root.store.note && root.store.note.bad ? root.store.note.text : ""; onAgain: { root.store.note = null; root.store.start() } }
    Column {
        visible: ["away", "out", "offline"].indexOf(root.store.place) >= 0
        anchors.centerIn: parent
        width: Math.min(400, parent.width - 2 * Theme.space5)
        spacing: Theme.space4
        Label {
            width: parent.width
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            text: root.store.place === "away" ? "The assistant of this computer does not run."
                : root.store.place === "offline" ? "The homelab does not answer. The chats are there again as soon as it does."
                : root.signing ? "Enter this code on the page that opened, and this window goes on by itself." : "Sign in to the homelab to write with the staff."
        }
        Label { visible: root.store.place === "out" && root.signing; anchors.horizontalCenter: parent.horizontalCenter; textStyle: "title"; font.family: Theme.mono; text: root.signing ? root.store.login.code : "" }
        Button {
            anchors.horizontalCenter: parent.horizontalCenter
            variant: root.signing || root.store.place === "offline" ? "default" : "primary"
            loading: root.store.trying
            text: root.store.place === "away" ? "Start it" : root.store.place === "offline" ? "Try again" : root.signing ? "Open the page again" : "Sign in"
            focus: true
            onClicked: if (root.store.place === "away") root.store.wake(); else if (root.store.place === "offline") root.store.look(); else root.store.signIn()
        }
    }
}

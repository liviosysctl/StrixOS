// The password of a Wi-Fi network, over the list of Settings › Network.
import QtQuick
import Strix

SettingsRow {
    id: root

    property string network
    property string error
    signal given(string secret)
    signal cancelled()

    onNetworkChanged: {
        field.text = ""
        if (root.network !== "") Qt.callLater(() => field.field.forceActiveFocus())
    }

    // Hidden it would keep the keyboard
    enabled: visible
    iconName: "lock"
    title: root.network
    text: root.error !== "" ? root.error : "Password, at least 8 characters"
    problem: root.error !== ""

    TextField {
        id: field
        width: 200
        anchors.verticalCenter: parent.verticalCenter
        echoMode: TextInput.Password
        placeholderText: "Password"
        onAccepted: if (go.enabled) go.clicked()
        Keys.onEscapePressed: root.cancelled()
    }
    Button {
        id: go
        anchors.verticalCenter: parent.verticalCenter
        text: "Join"
        variant: "primary"
        enabled: field.text.length >= 8
        onClicked: root.given(field.text)
    }
    Button { anchors.verticalCenter: parent.verticalCenter; text: "Cancel"; variant: "quiet"; onClicked: root.cancelled() }
}

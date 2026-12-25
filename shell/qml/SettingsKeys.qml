// Settings › Keys: tokens and SSH keys in one place, behind the password. SettingsKeyring holds them
// and speaks with strix-keys, KeysDrawer lays them out. Leaving the page locks it.
import QtQuick
import Strix

SettingsPage {
    id: page

    status: ring.unlocked ? "Open until you leave this page" : ""
    aside: Button { visible: ring.unlocked; iconName: "lock"; text: "Lock"; onClicked: ring.lock() }
    onActiveChanged: if (!active) ring.lock()

    SettingsKeyring { id: ring }

    SettingsGroup {
        visible: !ring.unlocked || ring.problem !== ""
        SettingsRow {
            visible: ring.problem !== ""
            iconName: "circle-alert"
            title: ring.unlocked ? "That did not work" : "Not unlocked"
            text: ring.problem
            problem: true
        }
        SettingsEmpty {
            standsFor: ["ssh-key"]
            visible: !ring.unlocked
            title: ring.unlocking ? "Waiting for your password" : "Locked"
            text: "Your password opens your tokens and SSH keys. Leaving this page locks them again."
            action: ring.unlocking ? "" : "Unlock"
            primary: true
            onTriggered: ring.unlock()
        }
    }

    // Only once there is something to show: a locked keyring has nothing behind it to list
    KeysDrawer {
        visible: ring.unlocked
        width: parent.width
        keys: ring
    }
}

// Settings › Keys: tokens and SSH keys in one place, behind the password. SettingsKeyring holds them
// and speaks with strix-keys, KeysDrawer lays them out. Leaving the page locks it.
import QtQuick
import Strix

SettingsPage {
    id: page

    status: ring.unlocked ? "Open until you leave this page" : "Locked"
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
            iconName: "lock"
            title: ring.unlocking ? "Waiting for your password" : "Tokens and SSH keys"
            text: "Apps ask for a key by its name and never keep its value. Your password opens this page; leaving it locks it again."
            action: ring.unlocking ? "" : "Unlock"
            primary: true
            onTriggered: ring.unlock()
        }
    }

    // Only once there is something to show: a locked keyring has nothing behind it to list
    SettingsGroup {
        visible: ring.unlocked
        Item {
            width: parent.width
            height: drawer.height + Theme.space4
            KeysDrawer {
                id: drawer
                x: Theme.space4
                width: parent.width - 2 * x
                keys: ring
            }
        }
    }
}

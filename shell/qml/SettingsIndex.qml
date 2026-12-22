// The pages of Settings: their groups, names, symbols and files, in the order of the list. The ids
// are addresses (strix-settings PAGE, shell/settings.toml for Search, the README): they stay when a
// page gets another name or place.
pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    readonly property var groups: [
        [
            { id: "network", title: "Network", icon: "wifi", file: "SettingsNetwork.qml", about: "Wi-Fi and cable" },
            { id: "bluetooth", title: "Bluetooth", icon: "bluetooth", file: "SettingsBluetooth.qml", about: "Headphones, mice and other devices" },
            { id: "phone", title: "Phone", icon: "smartphone", file: "SettingsPhone.qml", about: "The Strix app on your phone" },
            { id: "printers", title: "Printers", icon: "file-text", file: "SettingsPrinters.qml", about: "On this machine and on the network" }
        ],
        [
            { id: "themes", title: "Themes", icon: "palette", file: "SettingsThemes.qml", about: "The picture and the colours" },
            { id: "display", title: "Display", icon: "monitor", file: "SettingsDisplay.qml", about: "Screens, scale and night light" },
            { id: "sound", title: "Sound", icon: "volume-2", file: "SettingsSound.qml", about: "Speakers, microphones and volume" },
            { id: "hotkeys", title: "Hotkeys", icon: "keyboard", file: "SettingsHotkeys.qml", about: "Every key, and keys of your own" },
            { id: "input", title: "Input", icon: "mouse", file: "SettingsInput.qml", about: "Keyboard, mouse and touchpad" },
            { id: "apps", title: "Default apps", icon: "layout-grid", file: "SettingsApps.qml", about: "What opens links, files and media" }
        ],
        [
            { id: "account", title: "Account", icon: "shield", file: "SettingsAccount.qml", about: "Password and name for Git" },
            { id: "keys", title: "Keys", icon: "lock", file: "SettingsKeys.qml", about: "Tokens and SSH keys" }
        ],
        [
            { id: "power", title: "Power", icon: "zap", file: "SettingsPower.qml", about: "Energy, lock and sleep" },
            { id: "time", title: "Date and time", icon: "clock", file: "SettingsTime.qml", about: "Clock and time zone" },
            { id: "storage", title: "Storage", icon: "hard-drive", file: "SettingsStorage.qml", about: "What fills the disk" },
            { id: "backup", title: "Backup", icon: "cloud", file: "SettingsBackup.qml", about: "Copies away from this machine" },
            { id: "versions", title: "Versions", icon: "refresh-cw", file: "SettingsVersions.qml", about: "Updates, and the way back" },
            { id: "history", title: "History", icon: "history", file: "SettingsHistory.qml", about: "What was changed here, and undo" },
            { id: "about", title: "About", icon: "info", file: "SettingsAbout.qml", about: "This machine and its version" }
        ]
    ]
    readonly property var home: ({ id: "home", title: "This machine", icon: "", file: "SettingsHome.qml", about: "" })
    readonly property var pages: [].concat(...root.groups)
    /// Rows that live on another page now, by their old address
    readonly property var moved: ({ "about/update": "versions" })

    function find(id) { return root.pages.find(p => p.id === id) || root.home }
}

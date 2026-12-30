// The pages of Settings: their groups, names, symbols, signs and files, in the order of the list. The
// sign is what the owl turns into beside the title (StrixMark), "" for the owl itself and null for a
// page that shows it larger. The ids are addresses (strix-settings PAGE, shell/settings.toml for Search, the README): they stay when a
// page gets another name or place.
pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    readonly property var groups: [
        [
            { id: "network", title: "Network", icon: "wifi", sign: "network", file: "SettingsNetwork.qml", about: "Wi-Fi and cable" },
            { id: "bluetooth", title: "Bluetooth", icon: "bluetooth", sign: "network", file: "SettingsBluetooth.qml", about: "Headphones, mice and other devices" },
            { id: "phone", title: "Phone", icon: "smartphone", sign: "", file: "SettingsPhone.qml", about: "The Strix app on your phone" },
            { id: "printers", title: "Printers", icon: "file-text", sign: "settings", file: "SettingsPrinters.qml", about: "On this machine and on the network" }
        ],
        [
            { id: "assistant", title: "Assistant", icon: "top-hat", sign: null, file: "SettingsAssistant.qml", about: "Who keeps you company, and where" },
            { id: "themes", title: "Themes", icon: "palette", sign: "albums", file: "SettingsThemes.qml", about: "The picture and the colours" },
            { id: "display", title: "Display", icon: "monitor", sign: "settings", file: "SettingsDisplay.qml", about: "Screens, scale and night light" },
            { id: "sound", title: "Sound", icon: "volume-2", sign: "music", file: "SettingsSound.qml", about: "Speakers, microphones and volume" },
            { id: "hotkeys", title: "Hotkeys", icon: "keyboard", sign: "settings", file: "SettingsHotkeys.qml", about: "Every key, and keys of your own" },
            { id: "input", title: "Input", icon: "mouse", sign: "settings", file: "SettingsInput.qml", about: "Keyboard, mouse and touchpad" },
            { id: "apps", title: "Default apps", icon: "layout-grid", sign: "settings", file: "SettingsApps.qml", about: "What opens links, files and media" }
        ],
        [
            { id: "account", title: "Account", icon: "shield", sign: "login", file: "SettingsAccount.qml", about: "Password and name for Git" },
            { id: "keys", title: "Keys", icon: "lock", sign: "passwords", file: "SettingsKeys.qml", about: "Tokens and SSH keys" }
        ],
        [
            { id: "power", title: "Power", icon: "zap", sign: "power", file: "SettingsPower.qml", about: "Energy, lock and sleep" },
            { id: "time", title: "Date and time", icon: "clock", sign: "settings", file: "SettingsTime.qml", about: "Clock and time zone" },
            { id: "storage", title: "Storage", icon: "hard-drive", sign: "files", file: "SettingsStorage.qml", about: "What fills the disk" },
            { id: "backup", title: "Backup", icon: "cloud", sign: "backup", file: "SettingsBackup.qml", about: "Copies away from this machine" },
            { id: "versions", title: "Versions", icon: "refresh-cw", sign: "update", file: "SettingsVersions.qml", about: "Updates, and the way back" },
            { id: "history", title: "History", icon: "history", sign: "git", file: "SettingsHistory.qml", about: "What was changed here, and undo" },
            { id: "about", title: "About", icon: "info", sign: null, file: "SettingsAbout.qml", about: "This machine and its version" }
        ]
    ]
    readonly property var home: ({ id: "home", title: "This machine", icon: "", sign: "", file: "SettingsHome.qml", about: "" })
    readonly property var pages: [].concat(...root.groups)
    /// Rows that live on another page now, by their old address
    readonly property var moved: ({ "about/update": "versions" })

    function find(id) { return root.pages.find(p => p.id === id) || root.home }
}

// Every widget the desktop offers. A new one is a file in this folder whose root is a DeskWidget,
// and one entry here:
//   id       its name in widgets.json (`type`), never changed once it was released
//   name, icon, text   what the shelf shows: the text is one sentence that says what it is for
//   group    under which heading of the shelf it stands (`groups`)
//   words    more words the search of the shelf finds it by
//   file     its QML file
//   sizes    the sizes the shelf offers, the first one is what it comes in; min and max, the cells
//            it may be pulled to (2 by 2 up to 6 by 6 when not said)
//   options  what can be set for one of them, kept in `props` of its entry in widgets.json. The key
//            is a property of its root, and what the property holds in the file is the default:
//            key, name, type and a hint; type is switch, text, choice (choices: pairs of value and
//            name), number (min, max, step, unit), date, zone, zones, place, disk, path or apps
// (No brace in these lines: Quickshell takes a file for a singleton only by what stands before one.)
pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    readonly property var sizes: ({
        small: { name: "Small", w: 2, h: 2 },
        wide: { name: "Wide", w: 4, h: 2 },
        tall: { name: "Tall", w: 2, h: 4 },
        large: { name: "Large", w: 4, h: 4 }
    })
    readonly property var groups: [
        { id: "time", name: "Time", icon: "clock" },
        { id: "day", name: "Your day", icon: "calendar" },
        { id: "music", name: "Music and sound", icon: "music" },
        { id: "system", name: "System", icon: "cpu" },
        { id: "home", name: "Devices and homelab", icon: "server" },
        { id: "open", name: "Open quickly", icon: "layout-grid" },
        { id: "picture", name: "Pictures", icon: "image" }
    ]
    readonly property var all: ["small", "wide", "tall", "large"]

    readonly property var list: [
        // ------------------------------------------------------------ time
        { id: "clock", name: "Clock", group: "time", icon: "clock", file: "ClockWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "The time, large enough for the other side of the room.", words: "digital hour date",
            options: [{ key: "zone", name: "Time of", type: "zone" }] },
        { id: "analogue", name: "Clock face", group: "time", icon: "clock", file: "FaceWidget.qml", sizes: ["small", "wide", "tall", "large"],
            text: "An engraved dial with hands.", words: "analog analogue watch hands dial",
            options: [{ key: "seconds", name: "Second hand", type: "switch", hint: "Moves once a second while you see the desktop" }, { key: "zone", name: "Time of", type: "zone" }] },
        { id: "world", name: "World clocks", group: "time", icon: "globe", file: "WorldWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "What time it is where others are.", words: "time zone city abroad",
            options: [{ key: "zones", name: "Cities", type: "zones" }] },
        { id: "calendar", name: "Calendar", group: "time", icon: "calendar", file: "CalendarWidget.qml", sizes: ["large", "small", "wide", "tall"],
            text: "Today and its month; days with an event carry a mark.", words: "month date week day",
            options: [{ key: "weeks", name: "Numbers of the weeks", type: "switch" }] },
        { id: "timer", name: "Timer", group: "time", icon: "timer", file: "TimerWidget.qml", sizes: ["small", "wide", "tall", "large"],
            text: "A dial you turn to the minutes you want.", words: "countdown alarm minutes kitchen tea" },
        { id: "focus", name: "Focus rounds", group: "time", icon: "hourglass", file: "FocusWidget.qml", sizes: ["small", "wide", "tall", "large"],
            text: "Work in rounds with a break after each.", words: "pomodoro work break concentration",
            options: [{ key: "work", name: "Work", type: "number", min: 5, max: 90, step: 5, unit: "min" }, { key: "brief", name: "Short break", type: "number", min: 1, max: 30, step: 1, unit: "min" },
                { key: "rest", name: "Long break", type: "number", min: 5, max: 60, step: 5, unit: "min" }, { key: "rounds", name: "Rounds", type: "number", min: 2, max: 8, step: 1, unit: "" }] },
        { id: "countdown", name: "Countdown", group: "time", icon: "rocket", file: "CountdownWidget.qml", sizes: ["small", "wide", "tall", "large"],
            text: "The days until a date, or since one.", words: "days until birthday holiday date",
            options: [{ key: "title", name: "What for", type: "text", hint: "New Year" }, { key: "date", name: "Date", type: "date" }] },
        { id: "sky", name: "Sun and moon", group: "time", icon: "moon", file: "SkyWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "Sunrise, sunset and the moon tonight, worked out on this PC.", words: "sunrise sunset moon phase daylight",
            options: [{ key: "zone", name: "Seen from", type: "zone" }] },
        // ------------------------------------------------------------ the day
        { id: "weather", name: "Weather", group: "day", icon: "cloud-sun", file: "WeatherWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "Now, the next hours and the week, for a place you set.", words: "forecast temperature rain snow wind",
            options: [{ key: "place", name: "Place", type: "place", hint: "Open-Meteo gets the name you look for and the place, rounded to about 10 km, and nothing else" }, { key: "unit", name: "Degrees", type: "choice", choices: [["c", "Celsius"], ["f", "Fahrenheit"]] }] },
        { id: "agenda", name: "Next events", group: "day", icon: "calendar-clock", file: "AgendaWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "What comes next in the calendar of the Strix app.", words: "appointments planner schedule meeting" },
        { id: "todos", name: "To-dos", group: "day", icon: "list-todo", file: "TodosWidget.qml", sizes: ["tall", "small", "wide", "large"],
            text: "The to-dos of the Strix app, to tick off here.", words: "tasks list planner" },
        { id: "note", name: "Note", group: "day", icon: "sticky-note", file: "NoteWidget.qml", sizes: ["small", "wide", "tall", "large"],
            text: "A few lines you want to keep in sight.", words: "text memo sticky write", keeps: ["text"] },
        // ------------------------------------------------------------ music and sound
        { id: "playing", name: "Now playing", group: "music", icon: "disc-3", file: "PlayingWidget.qml", sizes: ["wide", "small", "tall", "large"], max: [5, 6],
            text: "The cover and the track, with its buttons.", words: "music player media song album spotify" },
        { id: "sound", name: "Sound", group: "music", icon: "volume-2", file: "SoundWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "The volume, where the sound goes and how loud each app is.", words: "volume speaker headphones output mixer mute" },
        // ------------------------------------------------------------ the system
        { id: "system", name: "System load", group: "system", icon: "cpu", file: "SystemWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "How busy this PC is, over the last two minutes.", words: "cpu ram load usage monitor",
            options: [{ key: "first", name: "Small shows", type: "choice", choices: [["processor", "Processor"], ["memory", "Memory"]] }] },
        { id: "graphics", name: "Graphics card", group: "system", icon: "monitor", file: "GraphicsWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "Load, memory, heat and power of the graphics card.", words: "gpu nvidia amd vram fan watt" },
        { id: "heat", name: "Temperatures", group: "system", icon: "thermometer", file: "HeatWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "The warmest part inside, and the others.", words: "temperature sensors hot degrees" },
        { id: "programs", name: "Busiest programs", group: "system", icon: "activity", file: "ProgramsWidget.qml", sizes: ["tall", "small", "wide", "large"],
            text: "Which programs take the most right now.", words: "processes top task manager cpu memory",
            options: [{ key: "by", name: "Sorted by", type: "choice", choices: [["processor", "Processor"], ["memory", "Memory"]] }] },
        { id: "storage", name: "Disks", group: "system", icon: "hard-drive", file: "StorageWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "How much room is left.", words: "disk storage space free ssd",
            options: [{ key: "disk", name: "Disk", type: "disk" }] },
        { id: "network", name: "Network", group: "system", icon: "wifi", file: "NetworkWidget.qml", sizes: ["wide", "small", "tall", "large"], max: [6, 4],
            text: "The connection and what goes over it.", words: "wifi wi-fi ethernet traffic download upload speed" },
        { id: "battery", name: "Power", group: "system", icon: "battery-medium", file: "BatteryWidget.qml", sizes: ["wide", "small", "tall", "large"], max: [4, 4],
            text: "The battery, or on a PC without one its power profile.", words: "battery energy profile performance saver charge" },
        { id: "version", name: "This system", group: "system", icon: "package", file: "VersionWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "The version of Strix, updates that are ready, and how long it runs.", words: "update version uptime kernel generation nixos backup restart" },
        // ------------------------------------------------------------ devices and homelab
        { id: "devices", name: "Batteries of devices", group: "home", icon: "mouse", file: "DevicesWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "How full the mouse, the headphones and the phone are.", words: "battery mouse keyboard headset controller phone bluetooth wireless" },
        { id: "homelab", name: "Homelab", group: "home", icon: "server", file: "HomelabWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "Which machines of the homelab answer, and what is wrong.", words: "server monitoring uptime machines incident" },
        // ------------------------------------------------------------ open quickly
        { id: "apps", name: "Apps", group: "open", icon: "layout-grid", file: "AppsWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "The apps you choose, one press away.", words: "launcher shortcuts favourites start programs",
            options: [{ key: "apps", name: "On it", type: "apps" }] },
        { id: "games", name: "Games", group: "open", icon: "gamepad-2", file: "GamesWidget.qml", sizes: ["wide", "small", "tall", "large"], max: [6, 6],
            text: "The games you played last on Steam, and for how long.", words: "steam play time hours library" },
        { id: "files", name: "Recent files", group: "open", icon: "file-text", file: "FilesWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "The files you opened last.", words: "documents history open" },
        // ------------------------------------------------------------ pictures
        { id: "picture", name: "Photos", group: "picture", icon: "image", file: "PictureWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "A photo of yours, or a folder that turns its pages.", words: "picture image slideshow frame",
            options: [{ key: "path", name: "Photo or folder", type: "path" }, { key: "minutes", name: "Next one after", type: "number", min: 1, max: 240, step: 1, unit: "min" }] },
        { id: "plate", name: "The plate", group: "picture", icon: "book-open", file: "PlateWidget.qml", sizes: ["wide", "small", "tall", "large"],
            text: "What the picture behind the desktop shows and who made it.", words: "wallpaper art engraving story title artist" }
    ]

    readonly property var byId: { const out = {}; for (const k of list) out[k.id] = k; return out }
    function of(type) { return byId[type] || null }
    function url(kind) { return Qt.resolvedUrl(kind.file) }
    function least(kind) { return kind && kind.min ? kind.min : [2, 2] }
    function most(kind) { return kind && kind.max ? kind.max : [6, 6] }
    /// It has this option, or keeps this by itself
    function takes(type, key) { const k = byId[type]; return !!k && ((k.options || []).some(o => o.key === key) || (k.keeps || []).includes(key)) }
    function has(type) { const k = byId[type]; return !!k && !!k.options && k.options.length > 0 }

    /// The kinds of a group ("" for all) that the words find
    function find(group, words) {
        const w = String(words).trim().toLowerCase()
        return list.filter(k => (w !== "" || group === "" || k.group === group)
            && w.split(/\s+/).every(p => (k.name + " " + k.words + " " + k.id).toLowerCase().includes(p)))
    }
}

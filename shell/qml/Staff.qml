// The staff as Strix sees them: GLaDOS, the seven cores, the turrets, Atlas and P-body live in
// the box (Aperture) and work all over the system. Outside Aperture they are seen where one of
// them has acted, in Strix's own surfaces: who sent a message (Notifications), who filed a to-do
// (Assistant, StrixApp), who waits for Livio's answer and whether GLaDOS is at work on what he
// asked (StaffSign in the bar). Their faces are portraits rendered from their figures on this
// machine (portraits.sh and import.sh icons of ApertureAssets, in ~/.local/share/strix/icons);
// without them each is the mark the design system gives a program (StaffMark).
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Notifications
import Qt.labs.folderlistmodel
import Strix.Shell

Singleton {
    id: root

    readonly property var names: ({
        glados: "GLaDOS", wheatley: "Wheatley", anxiety: "Anxiety Core", anger: "Anger Core",
        morality: "Morality Core", curiosity: "Curiosity Core", space: "Space Core",
        adventure: "Adventure Core", turrets: "Turrets", atlas: "Atlas", pbody: "P-body"
    })
    function name(who) { return names[who] || who }
    /// How each of them looks when nothing says otherwise: as on Aperture's sheet (ApModel)
    function mood(who) {
        return ["anger", "turrets", "anxiety"].indexOf(who) >= 0 ? "alert"
            : ["wheatley", "adventure", "atlas", "pbody"].indexOf(who) >= 0 ? "pleased"
            : ["curiosity", "space"].indexOf(who) >= 0 ? "curious" : "calm"
    }

    // ---------------------------------------------------------------- faces
    readonly property string faces: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/strix/icons"
    FolderListModel { id: faceFiles; folder: "file://" + root.faces; nameFilters: ["*.png"]; showDirs: false }
    /// The portrait of one of them in a mood, else its calm one, else nothing
    function portrait(who, mood) {
        let plain = ""
        for (let i = 0; i < faceFiles.count; i++) {
            const file = faceFiles.get(i, "fileName")
            if (file === who + "-" + mood + ".png") return faceFiles.get(i, "fileUrl")
            if (file === who + ".png") plain = faceFiles.get(i, "fileUrl")
        }
        return plain
    }

    // ---------------------------------------------------------------- who acted
    /// Which of them sent a notification, or "": strix-assistant sends their messages as the app
    /// GLaDOS with the name of who speaks as the title; a hint x-strix-staff names it outright
    function sender(n) {
        const hinted = n.hints ? n.hints["x-strix-staff"] : undefined
        if (hinted && names[hinted]) return hinted
        if (n.appName !== "GLaDOS") return ""
        for (const who in names) if (names[who] === n.summary) return who
        return "glados"
    }
    /// Which of them wrote a thing of the backend (`created_by`), or "": GLaDOS signs in as
    /// glados, and the shared memory calls her glados-bot
    function writer(createdBy) {
        return createdBy === "glados" || createdBy === "glados-bot" ? "glados" : ""
    }

    // ---------------------------------------------------------------- what they are at
    /// GLaDOS works on what Livio asked her in the sidebar (Assistant)
    property bool working: false
    /// The sidebar is open: he sees her at work there, the bar need not say it
    property bool watched: false
    /// Their messages Livio has not acknowledged yet, newest first: { id, channel, text, … }
    property var waiting: []
    function acknowledged(id) { root.waiting = root.waiting.filter(m => m.id !== id) }
    function load() {
        if (assistant.connected) assistant.call("messages", { limit: 20 }, r => root.waiting = (r || []).filter(m => !m.acked_at))
    }
    Backend {
        id: assistant
        service: "assistant"
        // Not signed in or not running: nobody is waiting, and nothing is said about it
        onFailed: () => {}
        onConnectedChanged: if (connected) root.load()
    }
    // A new message of theirs comes as a notification; one acknowledged elsewhere (Aperture, the
    // phone) is gone at the next look
    Connections {
        target: Notifs
        function onListChanged() {
            const last = Notifs.list[Notifs.list.length - 1]
            if (last && root.sender(last) !== "") later.restart()
        }
    }
    // A first look once the line to strix-assistant stands, then every two minutes
    Timer { id: later; interval: 1500; running: true; onTriggered: root.load() }
    Timer { interval: 120000; running: true; repeat: true; onTriggered: root.load() }
}

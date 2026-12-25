// The staff as Strix sees them: GLaDOS, the seven cores, the turrets, Atlas and P-body live in
// the box (Aperture) and work all over the system. Outside Aperture they are seen where one of
// them has acted, in Strix's own surfaces: who sent a message (Notifications, StrixApp), who filed
// a to-do (StrixApp), who talks (Chat) and who works on this desktop (StaffCursors). Their faces are
// portraits rendered from their figures on this machine (portraits.sh and import.sh icons of
// ApertureAssets, in ~/.local/share/strix/icons); without them each is the mark the design system
// gives a program (StaffMark).
pragma Singleton
import QtQuick
import Quickshell
import Strix
import Qt.labs.folderlistmodel

Singleton {
    id: root

    readonly property var names: ({
        glados: "GLaDOS", wheatley: "Wheatley", anxiety: "Anxiety Core", anger: "Anger Core",
        morality: "Morality Core", curiosity: "Curiosity Core", space: "Space Core",
        adventure: "Adventure Core", turrets: "Turrets", atlas: "Atlas", pbody: "P-body"
    })
    function name(who) { return names[who] || who }
    /// The pointers of those who may work on this desktop: drawings of our own
    /// (shell/figures/pointers.py), with the tip a sixteenth from the left and the top
    readonly property var pointers: ({ glados: "cursors/glados.png", wheatley: "cursors/wheatley.png" })
    function pointer(who) { return pointers[who] ? Qt.resolvedUrl(pointers[who]) : "" }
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
}

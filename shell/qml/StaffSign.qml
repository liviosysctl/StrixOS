// In the bar beside the bell, while one of the staff is at something Livio should know of:
// GLaDOS at work on what he asked her while her sidebar is closed (her face and a dot that
// breathes), and who of them waits for his answer to a message (their faces, the newest first,
// three at most). It is not there otherwise: gone when she has answered and the messages are
// acknowledged. A click opens the sidebar where that is: the chat, or the messages of the staff.
import QtQuick
import Quickshell
import Strix

Chip {
    id: sign

    readonly property bool busy: Staff.working && !Staff.watched
    /// Who has written, each once, the newest first
    readonly property var writers: {
        const seen = []
        for (const m of Staff.waiting) if (seen.indexOf(m.channel) < 0) seen.push(m.channel)
        return seen
    }
    readonly property var faces: (busy ? ["glados"] : []).concat(writers.filter(w => !busy || w !== "glados")).slice(0, 3)

    plate: false
    visible: faces.length > 0
    onClicked: {
        Popups.close()
        Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "assistant", sign.busy ? "chat" : "staff"])
    }

    Row {
        spacing: 2
        anchors.verticalCenter: parent.verticalCenter
        Repeater {
            model: sign.faces
            StaffMark {
                required property string modelData
                who: modelData
                mood: sign.busy && modelData === "glados" ? "curious" : Staff.mood(modelData)
                size: 18
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
    Dot { visible: sign.busy; live: true; anchors.verticalCenter: parent.verticalCenter }

    // In a window of its own: the bar is too low for a ToolTip
    Hint {
        of: sign
        text: {
            const lines = []
            if (sign.busy) lines.push("GLaDOS is working on what you asked")
            const m = Staff.waiting[0]
            if (m) lines.push(Staff.name(m.channel) + ": " + (m.text.length > 70 ? m.text.slice(0, 68) + " …" : m.text))
            if (Staff.waiting.length > 1) lines.push(Staff.waiting.length - 1 + " more from the staff")
            return lines.join("\n")
        }
    }
}

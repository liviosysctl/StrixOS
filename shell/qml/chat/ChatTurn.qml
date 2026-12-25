// One turn of a talk. What Livio said stands at the right on a plate of its own, what the staff
// answer runs as plain text: it is what one came to read. In a chat with several, each says who it
// is. Under an answer: what was done for it, the files that came out of it, a question that waits.
import QtQuick
import Strix
import qs

Item {
    id: root

    /// { who, text, passages, steps, took, files, asks, remarks, writing, after }
    required property var turn
    required property var app
    /// The width of what is read; the margin beside it holds the notes
    property real column: 620
    property bool margin: true
    /// More than one of the staff writes here
    property bool several: false
    readonly property bool mine: turn.who === "me"
    readonly property var remarks: turn.remarks || []

    implicitHeight: root.mine ? said.height : Math.max(answer.implicitHeight, notes.lowest)

    // ---------------------------------------------------------------- Livio
    Rectangle {
        id: said
        visible: root.mine
        x: root.column - width
        width: Math.min(root.column * 0.82, Math.max(own.implicitWidth, passages.implicitWidth) + 2 * Theme.space3)
        height: lines.implicitHeight + 2 * Theme.space2 + 2
        radius: Theme.radiusMd
        color: Theme.surfaceRaised
        Column {
            id: lines
            x: Theme.space3
            y: Theme.space2 + 1
            width: parent.width - 2 * x
            spacing: Theme.space2
            // Remarks that went out: each passage with what he said to it
            Column {
                id: passages
                visible: (root.turn.passages || []).length > 0
                width: parent.width
                spacing: Theme.space2
                Repeater {
                    model: root.turn.passages || []
                    Column {
                        required property var modelData
                        width: passages.width
                        Label { width: parent.width; elide: Text.ElideRight; textStyle: "motto"; color: Theme.textMuted; text: "“" + modelData.quote + "”" }
                        Label { width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 14; lineHeight: 20; text: modelData.note }
                    }
                }
            }
            Label { id: own; visible: text !== ""; width: Math.min(implicitWidth, root.column * 0.82 - 2 * Theme.space3); wrapMode: Text.WordWrap; font.pixelSize: 14; lineHeight: 20; text: root.mine ? root.turn.text || "" : "" }
        }
    }

    // ---------------------------------------------------------------- the staff
    StaffMark { id: face; visible: !root.mine && root.several; who: root.mine ? "glados" : root.turn.who; size: 22 }
    Column {
        id: answer
        visible: !root.mine
        x: root.several ? 22 + Theme.space3 : 0
        width: root.column - x
        spacing: Theme.space3

        Label { visible: root.several; height: 22; textStyle: "label"; text: root.mine ? "" : Staff.name(root.turn.who) }
        ChatSteps { visible: (root.turn.steps || []).length > 0; width: parent.width; steps: root.turn.steps || []; took: root.turn.took || ""; open: root.turn.unfolded === true; running: root.turn.writing === true }
        ChatText { id: words; visible: !root.mine && source !== ""; width: parent.width; source: root.mine ? "" : root.turn.text || ""; remarks: root.remarks }
        Column {
            visible: (root.turn.files || []).length > 0
            width: parent.width
            Repeater {
                model: root.turn.files || []
                ChatFileLine { required property var modelData; width: Math.min(parent.width, 420); file: modelData; chosen: root.app.file !== null && root.app.file.name === modelData.name; onClicked: root.app.file = modelData }
            }
        }
        Loader { active: !!root.turn.asks; visible: active; width: Math.min(parent.width, 520); sourceComponent: ChatAsk { asks: root.turn.asks } }
        ChatAfter { visible: root.turn.after === true; x: -7 }
    }

    // ---------------------------------------------------------------- the margin
    Item {
        id: notes
        /// Where the lowest note ends
        property real lowest: 0
        visible: root.margin && root.remarks.length > 0
        x: root.column + Theme.space5
        width: root.width - x
        function lay() {
            let free = 0
            for (let i = 0; i < beside.count; i++) {
                const note = beside.itemAt(i)
                if (!note) continue
                const at = words.spot(note.modelData.quote)
                note.at = at < 0 ? free : at + words.y
                note.y = Math.max(free, note.at)
                free = note.y + note.height + Theme.space4
            }
            notes.lowest = free
        }
        Timer { id: settle; interval: 30; running: notes.visible; onTriggered: notes.lay() }
        Repeater {
            id: beside
            model: root.remarks
            ChatRemark { width: notes.width; onHeightChanged: settle.restart() }
        }
    }
}

// What one of the staff does on a schedule: when, what, and whether it is on. A job that belongs to its
// own file can only be switched; Livio's are changed and deleted here.
import QtQuick
import Strix
import ".."
import "ChatLists.js" as Lists

Item {
    id: root

    required property var app
    required property string who
    readonly property var link: root.app.store.link
    ChatCall { id: line; store: root.app.store }
    /// null while they are read
    property var jobs: null
    property string trouble: ""
    property int leaving: 0
    readonly property var shownJobs: (root.jobs || []).filter(j => j.id !== root.leaving)
    /// The job that is changed, {} for a new one, null for none
    property var form: null

    onWhoChanged: { root.form = null; root.load() }
    Component.onCompleted: root.load()
    function load() {
        root.trouble = ""
        const who = root.who
        line.ask("jobs", {}, r => { if (root.who === who) root.jobs = (r || []).filter(j => j.who === who) }, why => root.trouble = why)
    }
    function put(job) {
        line.ask("job_put", job, () => { root.form = null; root.load() }, why => { root.app.store.complain(why); root.load() })
    }
    function drop(job) {
        root.leaving = job.id
        undo.offer("Deleted " + undo.title(job.text), () => root.leaving = 0, () => root.gone(job.id))
    }
    /// Also when the panel closes, so it goes over the link itself
    function gone(id) {
        const store = root.app.store
        root.link.ask("job_drop", { id: id }, () => { if (root) root.load() }, why => { store.complain(why); if (root) root.leaving = 0 })
    }

    ChatWait { anchors.fill: list; visible: root.jobs === null; trouble: root.trouble; text: "It is being read"; onAgain: root.load() }
    Flickable {
        id: list
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: undo.top; leftMargin: -Theme.space1; rightMargin: -Theme.space1 }
        contentHeight: all.implicitHeight + Theme.space4
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        visible: root.jobs !== null
        Column {
            id: all
            x: Theme.space1
            width: list.width - 2 * x
            Repeater {
                model: root.shownJobs
                Column {
                    id: job
                    required property var modelData
                    readonly property bool open: root.form !== null && root.form.id === modelData.id
                    width: all.width
                    Item {
                        visible: !job.open
                        width: parent.width
                        height: words.implicitHeight + at.implicitHeight + 2 * Theme.space3 + 2
                        HoverHandler { id: over }
                        Label { id: words; y: Theme.space3; width: parent.width - turn.width - Theme.space4; wrapMode: Text.WordWrap; color: job.modelData.on ? Theme.text : Theme.textMuted; text: job.modelData.fixed && job.modelData.title || job.modelData.text }
                        Label { id: at; anchors { left: parent.left; top: words.bottom; topMargin: 2; right: acts.left; rightMargin: Theme.space2 } elide: Text.ElideRight; textStyle: "caption"; color: Theme.textFaint; text: Lists.spoken(job.modelData.when) + (!job.modelData.on ? "" : job.modelData.next ? ", next " + Lists.moment(job.modelData.next) : "") }
                        Switch { id: turn; anchors { right: parent.right; verticalCenter: words.top; verticalCenterOffset: 10 } checked: job.modelData.on === true; Accessible.name: job.modelData.text; onToggled: root.put({ id: job.modelData.id, on: checked }) }
                        ChatActs {
                            id: acts
                            visible: !job.modelData.fixed
                            near: over.hovered
                            anchors { right: parent.right; bottom: parent.bottom; bottomMargin: 2 }
                            ChatAct { iconName: "pencil"; says: "Change it"; onClicked: root.form = job.modelData }
                            ChatAct { iconName: "trash-2"; says: "Delete it"; onClicked: root.drop(job.modelData) }
                        }
                    }
                    Loader { active: job.open; visible: active; width: parent.width; sourceComponent: form }
                    Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.border }
                }
            }
            Label { visible: root.jobs !== null && root.shownJobs.length === 0 && root.form === null; width: parent.width; bottomPadding: Theme.space2; wrapMode: Text.WordWrap; color: Theme.textMuted; text: "Nothing yet. A job begins a chat of its own at its hour." }
            Loader { active: root.form !== null && root.form.id === undefined; visible: active; width: parent.width; sourceComponent: form }
            Item { width: 1; height: Theme.space3 }
            Button { visible: root.form === null; iconName: "plus"; text: "New job"; onClicked: root.form = {} }
        }
    }
    Component { id: form; ChatJobForm { job: root.form; onShut: root.form = null; onKept: job => root.put(Object.assign(job, root.form.id === undefined ? { who: root.who, on: true } : { id: root.form.id })) } }
    UndoLine { id: undo; anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: Theme.space3 } active: root.app.shown }
}

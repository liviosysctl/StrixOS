// What Livio typed and did not send, kept over a restart of the shell: the words of every talk and the
// remarks in it. A private talk leaves nothing here.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root

    required property var store
    /// { key: { typed, remarks } }; the key of a talk is its id
    property var kept: ({})
    property var watched: []

    FileView {
        id: file
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/strix/chat.json"
        printErrors: false
        blockLoading: true
    }
    Component.onCompleted: { try { root.kept = JSON.parse(file.text()).drafts || {} } catch (e) {} }

    /// Gives a session back what was typed in it, and looks after it from now on
    function fill(session, key) {
        const was = root.kept[key]
        if (was) {
            session.typed = was.typed || ""
            for (const r of was.remarks || []) { const k = session.mark(r); session.note(k, r.note || "") }
        }
        root.watched.push({ session: session, key: key })
        session.typedChanged.connect(later.restart)
        session.remarks.countChanged.connect(later.restart)
        session.remarks.dataChanged.connect(later.restart)
        return session
    }
    /// The session goes, with nothing typed in it or with its talk
    function leave(session) {
        const w = root.watched.find(e => e.session === session)
        if (!w) return
        root.watched = root.watched.filter(e => e !== w)
        const kept = Object.assign({}, root.kept)
        delete kept[w.key]
        delete kept[session.talk]
        root.kept = kept
        later.restart()
    }
    Timer {
        id: later
        interval: 1200
        onTriggered: {
            const out = Object.assign({}, root.kept)
            for (const w of root.watched) {
                const s = w.session, remarks = []
                for (let i = 0; i < s.remarks.count; i++) { const r = s.remarks.get(i); remarks.push({ message: r.message, file: r.file, name: r.name, quote: r.quote, nth: r.nth, note: r.note }) }
                const key = s.talk !== "" ? s.talk : w.key
                if (key !== w.key) delete out[w.key]
                if (s.secret || s.typed.trim() === "" && remarks.length === 0) delete out[key]
                else out[key] = { typed: s.typed, remarks: remarks }
            }
            root.kept = out
            file.setText(JSON.stringify({ drafts: out }))
        }
    }
}

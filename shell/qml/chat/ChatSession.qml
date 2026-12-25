// One talk as it is open: its messages, what is typed and not sent yet, the remarks and the files
// that go with it. The views read it; ChatStore hands it what the service says.
import QtQuick

QtObject {
    id: root

    required property var store
    /// "" until the first message has gone out
    property string talk: ""
    property var who: []
    property string title: ""
    property string project: ""
    property string model: "auto"
    property bool secret: false
    /// { talk, message } when it is a question on the side
    property var origin: null
    property bool pinned: false
    property bool archived: false
    property string state: "idle"
    /// The messages are here; `trouble` says why they are not
    property bool loaded: false
    property string trouble: ""

    /// { message: ChatMessage }
    readonly property ListModel turns: ListModel {}
    readonly property bool several: root.who.length > 1
    /// One of them writes, or is about to
    readonly property bool busy: root.state === "working"

    // ------------------------------------------------------------------ what waits to be sent
    property string typed: ""
    /// { key, message, file, name, quote, nth, note }: what Livio has to say to a passage
    readonly property ListModel remarks: ListModel {}
    /// { id, name, type } once they arrived, { name, busy: true } before
    property var attached: []
    readonly property bool uploading: root.attached.some(f => f.busy === true)
    readonly property bool ready: !root.uploading && (root.typed.trim() !== "" || root.remarks.count > 0 || root.attached.length > 0)
    /// Remarks that belong to no message: to a file, or to a message of the staff
    readonly property int loose: { let n = 0; for (let i = 0; i < root.remarks.count; i++) if (root.remarks.get(i).message === 0) n++; return n }
    /// Nothing is typed, on its way or being written here
    readonly property bool idle: !root.busy && root.typed === "" && root.remarks.count === 0 && root.attached.length === 0 && root.find(0) < 0
    property int keys: 0

    /// Marks a passage; gives the key its note is written under
    function mark(passage) {
        root.remarks.append({ key: ++root.keys, message: passage.message || 0, file: passage.file || 0, name: passage.name || "", quote: passage.quote, nth: passage.nth || 0, note: "" })
        return root.keys
    }
    function seat(key) { for (let i = 0; i < root.remarks.count; i++) if (root.remarks.get(i).key === key) return i; return -1 }
    function note(key, words) { const i = root.seat(key); if (i >= 0 && root.remarks.get(i).note !== words) root.remarks.setProperty(i, "note", words) }
    function unmark(key) { const i = root.seat(key); if (i >= 0) root.remarks.remove(i) }

    // ------------------------------------------------------------------ what the service says
    function meet(talk) {
        root.talk = talk.id
        root.who = talk.who || []
        root.title = talk.title || ""
        root.project = talk.project || ""
        root.model = talk.model || "auto"
        root.secret = talk.private === true
        root.origin = talk.parent || null
        root.pinned = talk.pinned === true
        root.archived = talk.archived === true
        root.state = talk.state || "idle"
    }
    function load() {
        if (root.talk === "") { root.loaded = true; return }
        root.trouble = ""
        root.store.link.ask("talk", { id: root.talk }, r => {
            root.meet(r)
            root.merge(r.messages || [])
            root.loaded = true
        }, why => root.trouble = why)
    }
    function find(number) {
        for (let i = root.turns.count - 1; i >= 0; i--) if (root.turns.get(i).message.number === number) return i
        return -1
    }
    /// All messages anew: what is known stays the thing it was
    function merge(list) {
        const there = {}
        for (const m of list) there[m.id] = true
        for (let i = root.turns.count - 1; i >= 0; i--) {
            const m = root.turns.get(i).message
            if (m.number > 0 && !there[m.number]) root.remove(i)
        }
        if (root.turns.count > 0) { for (const m of list) root.put(m); return }
        // All at once: a long talk is then there at once
        root.turns.append(list.map(m => { const made = maker.createObject(root); made.take(m); return { message: made } }))
    }
    function put(m) {
        let at = root.find(m.id)
        // Livio's own words stand there already, on their way
        if (at < 0 && m.who === "me") at = root.underway(m.text)
        if (at >= 0) { root.turns.get(at).message.take(m); return }
        const made = maker.createObject(root)
        made.take(m)
        // What has not arrived yet stays at the end
        let place = root.turns.count
        while (place > 0) {
            const before = root.turns.get(place - 1).message
            if (before.number > 0 && before.number < m.id) break
            place--
        }
        root.turns.insert(place, { message: made })
    }
    function underway(text) {
        for (let i = 0; i < root.turns.count; i++) {
            const m = root.turns.get(i).message
            if (m.number === 0 && m.state === "sending" && m.text === text) return i
        }
        return -1
    }
    function remove(i) {
        const m = root.turns.get(i).message
        root.turns.remove(i)
        m.destroy()
    }
    function gone(number) { const i = root.find(number); if (i >= 0) root.remove(i) }

    /// More of a text that is being written. The letters come one by one and are joined a few times a
    /// second: that reads as quietly and costs a tenth
    function more(number, text) {
        const i = root.find(number)
        if (i < 0) return
        root.turns.get(i).message.coming += text
        join.start()
    }
    readonly property Timer join: Timer {
        interval: 60
        onTriggered: {
            for (let i = root.turns.count - 1; i >= 0; i--) {
                const m = root.turns.get(i).message
                if (m.coming === "") continue
                m.text += m.coming
                m.coming = ""
            }
        }
    }
    readonly property Component maker: Component { ChatMessage {} }

    // ------------------------------------------------------------------ what Livio does
    function say() {
        if (!root.ready) return false
        const passages = []
        for (let i = 0; i < root.remarks.count; i++) {
            const r = root.remarks.get(i)
            passages.push({ message: r.message || null, file: r.file || null, quote: r.quote, note: r.note.trim() })
        }
        const mine = maker.createObject(root)
        mine.take({ id: 0, who: "me", at: new Date().toISOString(), text: root.typed.trim(), passages: passages, files: root.attached, state: "sending" })
        root.turns.append({ message: mine })
        root.typed = ""
        root.remarks.clear()
        root.attached = []
        root.send(mine)
        return true
    }
    /// Also once more, for one that did not arrive
    function send(m) {
        m.state = "sending"
        m.error = ""
        const lost = why => { m.state = "unsent"; m.error = why }
        const go = () => root.store.link.ask("say", { talk: root.talk, text: m.text, passages: m.passages, files: m.files.map(f => f.id) }, r => {
            // The stream may have told of it before the answer did
            const at = r ? root.find(r.id) : -1
            if (at >= 0 && root.turns.get(at).message !== m) root.drop(m)
            else if (r) m.take(r)
            root.declined()
        }, lost)
        if (root.talk === "") root.store.begin(root, go, lost)
        else go()
    }
    /// Who writes on instead of answering a question has said no to it
    function declined() { for (let i = 0; i < root.turns.count; i++) { const m = root.turns.get(i).message; if (m.asks && m.decided === "") m.decided = "no" } }
    /// Takes away what did not arrive
    function drop(m) { for (let i = 0; i < root.turns.count; i++) if (root.turns.get(i).message === m) { root.remove(i); return } }

    function act(method, params, done) {
        root.store.link.ask(method, Object.assign({ talk: root.talk }, params), done, why => root.store.complain(why))
    }
    function stop() { root.act("stop", {}) }
    function again(number, model) { root.act("again", Object.assign({ message: number }, model ? { model: model } : {})) }
    function change(number, text) { root.act("say_change", { message: number, text: text }, () => root.load()) }
    function decide(m, yes) {
        m.decided = yes ? "yes" : "no"
        root.store.link.ask("decide", { talk: root.talk, message: m.number, approve: yes }, null, why => { m.decided = ""; root.store.complain(why) })
    }

    // ------------------------------------------------------------------ files
    /// `method` sends it and gives { id, name, type }, or { files: [...], text } from the clipboard:
    /// file_send { path }, file_paste, window_send
    function attach(method, params, name) {
        const waits = { name: name, busy: true, key: ++root.keys }
        root.attached = root.attached.concat([waits])
        root.store.link.ask(method, Object.assign(root.talk === "" ? {} : { talk: root.talk }, params), r => {
            const came = (r.files || (r.id ? [r] : [])).map((f, i) => Object.assign({ key: i ? ++root.keys : waits.key }, f))
            root.attached = [].concat(...root.attached.map(f => f.key === waits.key ? came : [f]))
            if (r.text) root.typed += r.text
        }, why => {
            root.attached = root.attached.filter(f => f.key !== waits.key)
            root.store.complain(why)
        })
    }
    /// A file of this talk has a new version
    function renew(file) {
        for (let i = 0; i < root.turns.count; i++) {
            const m = root.turns.get(i).message
            if (m.files.some(f => f.id === file.id)) m.files = m.files.map(f => f.id === file.id ? Object.assign({}, f, { version: file.version, size: file.size || f.size }) : f)
        }
    }
    function detach(key) { root.attached = root.attached.filter(f => f.key !== key) }
}

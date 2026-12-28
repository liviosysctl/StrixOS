// What can be done with files, and the way back from it. Nothing is written over and nothing is deleted without a
// question; every other deed keeps what takes it back.
import QtQuick
import Quickshell
import "FilesWords.js" as Words

Item {
    id: root

    required property var store
    /// The folder the keys act on, and the one beside it
    property var pane: null
    property var other: null
    signal said(string text, var undo)
    signal refreshed()
    signal renaming(var things)
    signal asked(var question)

    /// What takes each step back, the newest last
    property var steps: []
    function did(text, back) { steps = steps.concat(back).slice(-50); said(text, () => root.undo(back)) }
    function undo(step) {
        const back = step ?? steps[steps.length - 1]
        if (!back || !steps.includes(back)) return
        steps = steps.filter(s => s !== back)
        back()
    }
    function count(list) { return list.length === 1 ? Words.brief(Words.nameOf(list[0])) : Words.things(list.length) }
    function called(path) { return path === "trash:" ? "The trash" : Words.brief(store.called(path)) }
    /// The end of work with several things. What is done can be taken back, also where the rest went wrong
    function ended(text, back, got) {
        if (text !== "") did(got.error ? got.error + ". " + (got.note || text) : got.note || text, back)
        else if (got.error || got.note) said(got.error || got.note, null)
        root.refreshed()
    }
    function fetch(items) {
        if (!(items?.length > 0)) return root.refreshed()
        store.ask({ do: "restore", items: items }, got => { if (got.error) said(got.error, null); root.refreshed() })
    }
    /// What was just made goes to the trash, what was moved goes back, and what had to go for them comes back. In this order,
    /// or the old ones would find their names taken
    function unmake(made, gone, moved) {
        const rest = () => { if (moved?.length > 0) store.work("Moving", moved.map(d => d.to), { do: "back", items: moved, gone: gone }, () => root.refreshed()); else fetch(gone) }
        if (made.length === 0) return rest()
        store.ask({ do: "trash", from: made }, got => {
            if (got.none) erase(made.slice(got.done.length), "There is no trash where this lies.")
            else if (got.error) said(got.error, null)
            rest()
        })
    }

    function trash(paths) {
        if (paths.length === 0) return
        store.ask({ do: "trash", from: paths }, got => {
            if (got.done.length > 0) did(count(got.done.map(d => d.from)) + (got.done.length === 1 ? " is in the trash" : " are in the trash"), () => fetch(got.done))
            if (got.none) erase(paths.slice(got.done.length), "There is no trash where this lies.")
            else if (got.error) said(got.error, null)
            root.refreshed()
        })
    }
    function erase(paths, why) {
        if (paths.length === 0) return
        asked({ title: "Delete " + count(paths) + " for good?", text: (why ? why + " " : "") + "This cannot be taken back.", ways: [{ text: "Delete for good", look: "danger", then: () => store.ask({ do: "erase", from: paths }, got => { said(got.error ?? count(paths) + (paths.length === 1 ? " is deleted" : " are deleted"), null); root.refreshed() }) }] })
    }
    function outOfTrash(things) { return things.map(e => ({ bin: e.bin, name: e.kept, from: e.from })) }
    function empty(things) { store.ask({ do: "erase", items: outOfTrash(things) }, got => { said(got.error ?? Words.things(got.done) + " deleted", null); root.refreshed() }) }

    /// Asks what to do with names that are there already, and goes on with "both", "replace" or "skip"
    function seat(paths, to, then) {
        store.ask({ do: "taken", from: paths, path: to }, got => {
            const names = got.names
            if (names.length === 0) return then("both")
            asked({
                title: names.length === 1 ? called(to) + " has a " + Words.brief(names[0]) + " already" : called(to) + " has " + names.length + " of these names already",
                // Others put the two folders together instead, so it has to be said
                text: got.folders === 0 ? "What is replaced goes to the trash." : names.length === 1 ? "The whole folder is replaced, the old one goes to the trash." : "What is replaced goes to the trash, a folder with everything in it.",
                ways: (paths.length > names.length ? [{ text: "Leave out", then: () => then("skip") }] : []).concat([{ text: "Replace", then: () => then("replace") }, { text: "Keep both", look: "primary", then: () => then("both") }])
            })
        })
    }
    function move(paths, to) {
        paths = paths.filter(p => p !== to && Words.folderOf(p) !== to)
        if (paths.length === 0) return
        seat(paths, to, how => store.work("Moving", paths, { do: "move", from: paths, path: to, how: how }, got => {
            // What could not leave its place is only copied
            const all = got.done.map(d => d.to).concat(got.made)
            if (all.length > 0 && pane.path === to) pane.wish = all[0]
            ended(all.length > 0 ? count(all) + " moved to " + called(to) : "", () => unmake(got.made, got.gone, got.done), got)
        }))
    }
    function copy(paths, to) {
        if (paths.length === 0) return
        seat(paths, to, how => store.work("Copying", paths, { do: "copy", from: paths, path: to, how: how }, got => {
            if (got.made.length > 0 && pane.path === to) pane.wish = got.made[0]
            ended(got.made.length > 0 ? count(got.made) + " copied" : "", () => unmake(got.made, got.gone), got)
        }))
    }
    /// An earlier version, or something only a snapshot still has
    function bring(paths, to, text) {
        store.work("Copying", paths, { do: "copy", from: paths, path: to, how: "both" }, got => {
            if (got.made.length > 0) pane.wish = got.made[0]
            ended(got.made.length > 0 ? text : "", () => unmake(got.made), got)
        })
    }
    function drop(paths, to, copies) {
        if (to === "trash:") trash(paths)
        else if (copies) copy(paths, to)
        else move(paths, to)
    }
    function paste() {
        if (pane.bin || pane.hits !== null) return
        const to = pane.path
        store.ask({ do: "clip" }, got => {
            const own = store.clip && got.paths && store.clip.paths.join("\n") === got.paths.join("\n")
            if (got.paths?.length > 0) { if (own ? store.clip.cut : got.cut) { store.letGo(); move(got.paths, to) } else copy(got.paths, to) }
            else if (got.image) store.ask({ do: "paste", path: to, kind: got.image }, made => { pane.wish = made; did("The picture is " + count([made]), () => unmake([made])); root.refreshed() })
            else said("Nothing to paste", null)
        })
    }
    function rename(plan) {
        if (plan.length === 0) return
        const done = []
        let open = plan.length
        const end = () => {
            if (--open > 0) return
            if (done.length > 0) {
                pane.wish = done[0].to
                did(done.length === 1 ? "Renamed to " + count([done[0].to]) : done.length + " things renamed", () => { for (const d of done.slice().reverse()) store.ask({ do: "rename", path: d.to, to: d.from }, () => root.refreshed()) })
            }
            root.refreshed()
        }
        for (const p of plan) { const to = Words.join(Words.folderOf(p.path), p.to); store.ask({ do: "rename", path: p.path, to: to }, () => { done.push({ from: p.path, to: to }); end() }, error => { said(error, null); end() }) }
    }
    function make(what, name) {
        if (pane.bin || pane.hits !== null) return
        store.ask({ do: what, path: pane.path, name: name }, made => { pane.wish = made; root.refreshed(); did(what === "mkdir" ? "A new folder is made" : "A new file is made", () => unmake([made])); renaming([{ path: made, name: Words.nameOf(made), folder: what === "mkdir" }]) })
    }

    function pack(paths) {
        const folder = Words.folderOf(paths[0])
        const name = paths.length > 1 ? store.called(folder) : Words.nameOf(paths[0])
        asked({
            title: "Pack " + count(paths), text: "Zip opens everywhere, 7z and tar.zst are smaller.",
            fields: [{ label: "Name", value: name }], kinds: ["zip", "7z", "tar.zst"],
            ways: [{ text: "Pack", look: "primary", then: (values, kind) => store.work("Packing", paths, { do: "pack", from: paths, name: (values[0].trim() || name) + "." + kind }, made => { pane.wish = made; did("Packed into " + count([made]), () => unmake([made])); root.refreshed() }) }]
        })
    }
    /// Asks for the password for as long as it is not the right one
    function unpack(path, password) {
        store.work("Unpacking", [path], { do: "unpack", path: path, password: password ?? "" }, made => { pane.wish = made; did("Unpacked into " + count([made]), () => unmake([made])); root.refreshed() }, error => {
            const wrong = error.startsWith("That was not the right one")
            if (error === "It has a password" || wrong) asked({ title: count([path]) + " has a password", text: wrong ? error + "." : "", fields: [{ label: "Password", secret: true }], ways: [{ text: "Unpack", look: "primary", then: values => unpack(path, values[0]) }] })
            else said(error === "Stopped" ? error : count([path]) + " could not be unpacked: " + error.replace(/^[A-Z](?=[a-z]* )/, c => c.toLowerCase()), null)
        })
    }
    function connect(address, name, why) {
        asked({
            title: "Connect to a server", text: why ?? "",
            fields: [{ label: "Address", value: address ?? "", hint: "smb://server/folder or sftp://server" }, { label: "Name", value: name ?? "", hint: "Empty for a guest" }, { label: "Password", secret: true }],
            ways: [{ text: "Connect", look: "primary", then: values => mount(values[0].trim(), values[1].trim(), values[2]) }]
        })
    }
    function mount(address, name, password) {
        store.work("Opening", [address], { do: "mount", uri: address, user: name, password: password }, path => { if (path) pane.go(path); else said("It is open", null) }, error => address.startsWith("mtp:") || address.startsWith("gphoto2:") ? said(error + ". Unlock the phone and let it share files", null) : connect(address, name, error + "."))
    }
    function eject(drive) { store.work("Letting go of", [drive.name], { do: "eject", path: drive.path }, off => { said(off ? drive.name + " can be pulled out" : drive.name + " is closed", null); for (const p of [pane, other]) if (p && Words.lies(p.path, drive.path)) p.go(store.home) }) }

    function act(what, things) {
        const paths = things.map(e => e.path)
        if (what === "folder") make("mkdir", "New folder")
        else if (what === "file") make("touch", "New file.txt")
        else if (what === "paste") paste()
        else if (what === "terminal") store.start(store.terminal.concat("--working-directory=" + (pane.bin ? store.home : things.length === 1 && things[0].folder ? paths[0] : pane.path)))
        else if (what === "edit") store.start([Quickshell.env("FILES_EDITOR"), paths[0] ?? pane.path])
        else if (paths.length === 0) return
        else if (what === "restore") store.ask({ do: "restore", items: outOfTrash(things) }, got => { said(got.error ?? count(got.done) + (got.done.length === 1 ? " is back" : " are back"), null); root.refreshed() })
        else if (what === "erase") { if (pane.bin) asked({ title: "Delete " + (things.length === 1 ? Words.brief(things[0].name) : Words.things(things.length)) + " for good?", text: "This cannot be taken back.", ways: [{ text: "Delete for good", look: "danger", then: () => empty(things) }] }); else erase(paths) }
        else if (what === "copy" || what === "cut") { store.hold(paths, what === "cut"); said(count(paths) + (what === "cut" ? " ready to be moved" : " copied, ready to paste"), null) }
        else if (what === "path") { store.start(["wl-copy", paths.join("\n")]); said("The path is copied", null) }
        else if (pane.bin) return
        else if (what === "here") bring(paths, pane.path, count(paths) + (paths.length === 1 ? " is back" : " are back"))
        else if (pane.past) return
        else if (what === "rename") renaming(things)
        else if (what === "trash") trash(paths)
        else if (what === "pack") pack(paths)
        else if (what === "unpack") for (const p of paths) unpack(p)
        else if (what === "phone") { store.start([Quickshell.env("FILES_PHONE"), "send"].concat(paths)); said(count(paths) + (paths.length === 1 ? " goes to the phone" : " go to the phone"), null) }
    }
}

// The disks and how full they are: one df a minute for all of them. A disk mounted at several places
// (the subvolumes of btrfs) is one, named after the shortest of them. What the machine starts from and
// images that only can be read are none, as for Settings (packages/desk/src/disks.rs).
pragma Singleton
import QtQuick
import Quickshell.Io

Reader {
    id: root

    /// { path, name, size, used, free } in bytes, the system first, then by path
    property var list: []
    function at(path) { return root.list.find(d => d.path === path) || root.list[0] || null }
    function nameOf(path) { const n = path.split("/").pop(); return n === "" ? "System" : n[0].toUpperCase() + n.slice(1) }

    onOnChanged: if (on) df.running = true
    Timer { interval: 60000; running: root.on; repeat: true; onTriggered: df.running = true }
    Process {
        id: df
        command: ["env", "LC_ALL=C", "df", "-B1", "--local", "--output=source,fstype,size,used,avail,target"]
        stdout: StdioCollector {
            onStreamFinished: {
                const found = {}
                for (const line of text.split("\n").slice(1)) {
                    const f = line.trim().split(/\s+/)
                    if (f.length < 6 || !f[0].startsWith("/dev/") || /^(squashfs|erofs|iso9660|udf|cramfs|romfs)$/.test(f[1])) continue
                    const path = f.slice(5).join(" "), had = found[f[0]]
                    if (/^\/(boot|efi)(\/|$)/.test(path) || had && had.path.length <= path.length) continue
                    // What only the administrator may fill counts as used: free is what one can still save
                    const free = Number(f[4]), used = Number(f[3])
                    found[f[0]] = { path: path, name: root.nameOf(path), size: used + free, used: used, free: free }
                }
                const list = Object.keys(found).map(k => found[k]).filter(d => d.size > 0)
                list.sort((a, b) => a.path === "/" ? -1 : b.path === "/" ? 1 : a.path < b.path ? -1 : 1)
                if (JSON.stringify(list) !== JSON.stringify(root.list)) root.list = list
            }
        }
    }
}

// How warm it is inside: the sensors the kernel lists (hwmon), under the names one knows, and the
// graphics card. The same kind of part counts once, with its warmest one (two bars of memory).
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Reader {
    id: root

    /// { name, heat in degrees Celsius, high: where it is too warm }, the warmest first
    property var list: []
    property bool looked: false

    // chip: [name, the least it counts as too warm]
    readonly property var parts: ({
        coretemp: ["Processor", 95], k10temp: ["Processor", 90], zenpower: ["Processor", 90], cpu_thermal: ["Processor", 85],
        amdgpu: ["Graphics", 95], nouveau: ["Graphics", 90], nvme: ["Disk", 75], drivetemp: ["Disk", 60], spd5118: ["Memory", 80], jc42: ["Memory", 80],
        acpitz: ["Board", 90], iwlwifi_1: ["Wi-Fi", 90], mt7921_phy0: ["Wi-Fi", 90], mt7925_phy0: ["Wi-Fi", 90]
    })
    /// { path, name, high }
    property var files: []

    onOnChanged: if (on) { if (!root.looked) find.running = true; Pulse.hurry() }
    Use { of: Pulse; when: root.on }
    Use { of: Graphics; when: root.on }

    // Every chip with its first sensor: the one that stands for the whole of it
    Process {
        id: find
        command: ["sh", "-c", "for h in /sys/class/hwmon/hwmon*; do [ -r \"$h/temp1_input\" ] && echo \"$(cat \"$h/name\")|$h/temp1_input|$(cat \"$h/device/model\" 2>/dev/null)\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = []
                for (const line of text.split("\n")) {
                    const f = line.split("|")
                    const part = root.parts[f[0]]
                    if (f.length === 3 && part) out.push({ path: f[1], name: part[0], high: part[1] })
                }
                root.files = out
                root.looked = true
            }
        }
    }
    Instantiator {
        id: views
        model: root.on ? root.files : []
        FileView { required property var modelData; path: modelData.path; printErrors: false }
    }
    Connections {
        target: Pulse
        enabled: root.on
        // Heat is slow: every other beat
        function onRead() { if (Pulse.beats % 2 === 1) for (let i = 0; i < views.count; i++) views.objectAt(i).reload() }
        function onShow() {
            const seen = {}
            const add = (name, heat, high) => { if (heat > 0 && heat < 150 && (!seen[name] || seen[name].heat < heat)) seen[name] = { name: name, heat: heat, high: high } }
            for (let i = 0; i < views.count; i++) {
                const v = views.objectAt(i)
                add(v.modelData.name, Number(v.text()) / 1000, v.modelData.high)
            }
            if (Graphics.state === "ready") add("Graphics", Graphics.heat, 88)
            const list = Object.keys(seen).map(k => seen[k]).sort((a, b) => b.heat - a.heat)
            if (JSON.stringify(list) !== JSON.stringify(root.list)) root.list = list
        }
    }
}

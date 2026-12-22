// The graphics card: load, memory, heat, power and fan. AMD tells it in files of the kernel; NVIDIA
// has none, so one nvidia-smi runs as long as somebody looks and tells a line every beat. A card
// that sleeps (the second one of a laptop) is left asleep.
pragma Singleton
import QtQuick
import Quickshell.Io

Reader {
    id: root

    property string name: ""
    /// "looking", "none", "asleep" or "ready"
    property string state: "looking"
    /// NaN where the card does not tell
    property real load: 0
    property real memoryUsed: NaN
    property real memoryTotal: NaN
    property real heat: NaN
    property real power: NaN
    property real fan: NaN
    property var loads: []
    readonly property int keep: 90

    // What was found, once: kind and folder of the card
    property string kind: ""
    property string folder: ""
    property string sensors: ""
    property var line: null

    onOnChanged: if (on) { if (root.kind === "" || root.state === "asleep") find.running = true; Pulse.hurry() }
    Use { of: Pulse; when: root.on }

    // The first card that tells its load. A dedicated card (it has a memory of its own) goes first
    Process {
        id: find
        command: ["sh", "-c", "for d in /sys/class/drm/card[0-9]/device; do [ -e \"$d/vendor\" ] || continue\n"
            + "h=$(echo \"$d\"/hwmon/hwmon*); echo \"$(cat \"$d/vendor\")|$d|$h|$(cat \"$d/power/runtime_status\" 2>/dev/null)|$(cat \"$d/mem_info_vram_total\" 2>/dev/null)|$([ -e \"$d/gpu_busy_percent\" ] && echo busy)\"; done; command -v nvidia-smi"]
        stdout: StdioCollector {
            onStreamFinished: {
                const cards = text.split("\n").map(l => l.split("|")).filter(f => f.length === 6)
                const smi = /nvidia-smi\s*$/.test(text)
                const nvidia = cards.find(c => c[0] === "0x10de")
                const amd = cards.filter(c => c[5] === "busy").sort((a, b) => Number(b[4]) - Number(a[4]))[0]
                if (nvidia && smi) {
                    root.kind = "nvidia"
                    root.state = nvidia[3] === "suspended" ? "asleep" : root.state === "ready" ? "ready" : "looking"
                } else if (amd) {
                    root.kind = "amd"
                    root.folder = amd[1]
                    root.sensors = amd[2].indexOf("*") < 0 ? amd[2].split(" ")[0] : ""
                    root.name = "Radeon"
                } else {
                    root.kind = "none"
                    root.state = "none"
                }
            }
        }
    }

    Process {
        running: root.on && root.kind === "nvidia" && root.state !== "asleep"
        command: ["nvidia-smi", "--query-gpu=name,utilization.gpu,memory.used,memory.total,temperature.gpu,power.draw,fan.speed", "--format=csv,noheader,nounits", "--loop=2"]
        stdout: SplitParser { onRead: line => root.line = line.split(",").map(s => s.trim()) }
        onExited: code => { if (code !== 0 && root.state === "looking") root.state = "none" }
    }

    component Told: FileView { printErrors: false }
    Told { id: busy; path: root.folder && root.folder + "/gpu_busy_percent" }
    Told { id: used; path: root.folder && root.folder + "/mem_info_vram_used" }
    Told { id: total; path: root.folder && root.folder + "/mem_info_vram_total" }
    Told { id: heat; path: root.sensors && root.sensors + "/temp1_input" }
    Told { id: power; path: root.sensors && root.sensors + "/power1_average" }
    Told { id: fan; path: root.sensors && root.sensors + "/fan1_input" }
    Told { id: fanMax; path: root.sensors && root.sensors + "/fan1_max" }

    function number(text, unit) { return /^[\d.]+$/.test(String(text).trim()) ? Number(text) * (unit || 1) : NaN }
    Connections {
        target: Pulse
        enabled: root.on
        function onRead() { if (root.kind === "amd") for (const f of [busy, used, total, heat, power, fan]) if (f.path !== "") f.reload() }
        function onShow() {
            if (root.kind === "amd") {
                const l = root.number(busy.text(), 0.01)
                if (isNaN(l)) return
                root.load = l
                root.memoryUsed = root.number(used.text())
                root.memoryTotal = root.number(total.text())
                root.heat = root.number(heat.text(), 0.001)
                root.power = root.number(power.text(), 1e-6)
                root.fan = root.number(fan.text()) / root.number(fanMax.text())
            } else if (root.line && root.line.length >= 7) {
                const f = root.line
                root.name = f[0].replace(/^NVIDIA /, "")
                root.load = root.number(f[1], 0.01) || 0
                root.memoryUsed = root.number(f[2], 1048576)
                root.memoryTotal = root.number(f[3], 1048576)
                root.heat = root.number(f[4])
                root.power = root.number(f[5])
                root.fan = root.number(f[6], 0.01)
            } else return
            root.state = "ready"
            root.loads = root.loads.concat([root.load]).slice(-root.keep)
        }
    }
}

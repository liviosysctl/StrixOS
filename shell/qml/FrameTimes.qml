// The time each frame of the shell takes, on a small plate at the bottom left: frames per second, the
// mean and the slowest of the last two seconds, and the last 120 frames as bars against the line of
// one frame at 60 Hz. A bar above the line is a frame that came late: there the motion stutters.
// The shell's windows share one thread for their animations and bindings, so a slow one shows here
// whichever window caused it. Clicks pass through; it only runs while shown (Frames).
import QtQuick
import Quickshell
import Quickshell.Wayland
import Strix

Scope {
    LazyLoader {
        active: Frames.shown

        PanelWindow {
            id: win

            WlrLayershell.namespace: "strix-frames"
            WlrLayershell.layer: WlrLayer.Overlay
            exclusionMode: ExclusionMode.Ignore
            anchors { bottom: true; left: true }
            margins { bottom: Theme.space4; left: Theme.space4 }
            implicitWidth: plate.width
            implicitHeight: plate.height
            color: "transparent"
            // Nothing here takes the pointer
            mask: Region {}

            /// Milliseconds of the last frames, oldest first
            property var times: []
            readonly property int kept: 120
            readonly property real budget: 1000 / 60
            property string rate: ""
            property string spread: ""

            FrameAnimation {
                running: true
                onTriggered: {
                    const next = win.times.length >= win.kept ? win.times.slice(1) : win.times.slice()
                    next.push(frameTime * 1000)
                    win.times = next
                    bars.requestPaint()
                }
            }

            // The words change twice a second, so they can be read
            Timer {
                interval: 500
                running: true
                repeat: true
                triggeredOnStart: true
                onTriggered: {
                    const recent = win.times.slice(-120)
                    if (recent.length === 0) return
                    let sum = 0
                    let worst = 0
                    for (const t of recent) { sum += t; worst = Math.max(worst, t) }
                    const mean = sum / recent.length
                    win.rate = Math.round(1000 / mean) + " frames a second"
                    win.spread = "mean " + mean.toFixed(1) + " ms, slowest " + worst.toFixed(1) + " ms"
                }
            }

            Rectangle {
                id: plate
                width: 260
                height: column.implicitHeight + 2 * Theme.space3
                radius: Theme.radiusMd
                color: Theme.smoke(Theme.surface)
                border.width: Theme.lineHair
                border.color: Theme.glassEdge

                Column {
                    id: column
                    x: Theme.space3
                    y: Theme.space3
                    width: parent.width - 2 * Theme.space3
                    spacing: Theme.space1

                    Label { textStyle: "label"; color: Theme.text; text: win.rate }
                    Label { textStyle: "caption"; color: Theme.textMuted; text: win.spread; font.family: Theme.mono }

                    Canvas {
                        id: bars
                        width: parent.width
                        height: 48
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.reset()
                            // Two frames tall: the line of one frame stands in the middle
                            const scale = height / (2 * win.budget)
                            const step = width / win.kept
                            const start = win.kept - win.times.length
                            for (let i = 0; i < win.times.length; i++) {
                                const t = win.times[i]
                                ctx.fillStyle = t > win.budget * 1.5 ? Theme.error : t > win.budget * 1.1 ? Theme.warning : Theme.textFaint
                                const h = Math.min(height, Math.max(1, t * scale))
                                ctx.fillRect((start + i) * step, height - h, Math.max(1, step - 1), h)
                            }
                            ctx.fillStyle = Theme.textMuted
                            ctx.fillRect(0, Math.round(height - win.budget * scale), width, 1)
                        }
                    }
                }
            }
        }
    }
}

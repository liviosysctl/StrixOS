// Whether the frame times of the shell show (FrameTimes): Search "Frame times", Settings › About, or
// `qs -c strix ipc call frames toggle`. Not kept: they are for looking for what stutters, not for
// every day.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool shown: false

    IpcHandler {
        target: "frames"
        function toggle(): void { root.shown = !root.shown }
        function isShown(): bool { return root.shown }
    }
}

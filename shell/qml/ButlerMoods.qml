// The moods of the assistant for the head of the design system (StrixButler), which knows eight of them: what it cannot
// draw becomes the nearest it can.
pragma Singleton
import QtQuick
import Quickshell

Singleton {
    readonly property var nearest: ({ searching: "thinking", working: "thinking", asking: "listening", lost: "asleep", cheer: "done", nod: "done", quiet: "rest" })
    readonly property var known: ["rest", "greeting", "listening", "thinking", "talking", "done", "fault", "asleep"]
    function plain(mood) { return known.indexOf(mood) >= 0 ? mood : nearest[mood] || "rest" }
}

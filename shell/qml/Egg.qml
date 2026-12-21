// The lab's small jokes. GLaDOS and her staff live in this machine (Aperture.qml); now and then
// a quiet line of theirs takes the place of a filler text: an empty list, a placeholder, the
// date on the desktop. Never a status, never an error, never in the way: the real text always
// stays, the joke only adds to it or stands where nothing was said.
//
//   chance(key, n)   true about once in n, never twice in a row for the same key
//   occasion         the line of a day the lab remembers, else ""
//
// The days: 10 October (Portal came out, 2007: the Enrichment Center opened its doors) and
// 19 April (Portal 2 came out, 2011). No year is named.
pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    property var last: ({})
    function chance(key, n) {
        const hit = !root.last[key] && Math.random() < 1 / Math.max(1, n)
        root.last[key] = hit
        return hit
    }

    property date today: new Date()
    Timer { interval: 600000; running: true; repeat: true; onTriggered: root.today = new Date() }
    readonly property string occasion: {
        const day = (root.today.getMonth() + 1) + "-" + root.today.getDate()
        if (day === "10-10") return "The Enrichment Center opened its doors today. Thank you for participating."
        if (day === "4-19") return "Today the testing began. Again."
        return ""
    }
}

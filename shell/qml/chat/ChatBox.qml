// The field of a form that takes more than one line. It grows with the words.
import QtQuick
import Strix

Rectangle {
    id: root

    property alias words: lines
    property alias text: lines.text
    property alias hint: lines.hint
    property real least: 84
    signal sent()

    height: Math.max(root.least, lines.implicitHeight + 2 * Theme.space2)
    radius: Theme.radiusMd
    color: Theme.alpha(Theme.surfaceSunken, 0.5)
    border { width: Theme.lineHair; color: lines.activeFocus ? Theme.focus : Theme.alpha(Theme.text, 0.28) }
    ChatWords { id: lines; x: Theme.space2; y: Theme.space2; width: parent.width - 2 * x; height: parent.height - 2 * y; small: true; onSent: root.sent() }
}

// Counts somebody in at a Reader while `when` holds, and out again when it goes:
//   Use { of: Load; when: widget.live }
import QtQuick

QtObject {
    id: root

    property var of: null
    property bool when: true
    /// The reader it is counted in at
    property var held: null

    function settle() {
        const want = root.when ? root.of : null
        if (root.held === want) return
        if (root.held) root.held.users -= 1
        root.held = want
        if (want) want.users += 1
    }
    onOfChanged: settle()
    onWhenChanged: settle()
    Component.onCompleted: settle()
    Component.onDestruction: if (root.held) root.held.users -= 1
}

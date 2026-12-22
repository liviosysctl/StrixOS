// A question over Settings: a dialog on a ground of its own, as nothing blurs the page under it. The
// way out has the focus: Enter by mistake destroys nothing.
import QtQuick
import Strix

Dialog {
    // The dialog of StrixUI leaves its height at 0, and its plate with it
    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
    background: Item {
        Rectangle { anchors.fill: parent; radius: Theme.radiusLg; color: Theme.background }
        Surface { anchors.fill: parent; elevation: "panel" }
    }
    onOpened: {
        const way = contentItem.nextItemInFocusChain(true)
        if (way) way.forceActiveFocus(Qt.TabFocusReason)
    }
}

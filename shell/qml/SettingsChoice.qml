// One of several, as a list that opens under the value: for more than four options and for long names, where Segmented
// has no room. It is the Select of StrixUI in the measures of a row; a long list is looked through by typing.
//   SettingsChoice { model: ["Never", "5 min"]; currentIndex: 1; onTaken: index => ... }
import QtQuick
import Strix

Select {
    id: root

    /// Shown while none of them is chosen
    property string placeholder: "Choose"
    /// The widest it gets; a longer name is cut in the button and whole in the list
    property real most: 240
    /// The narrowest: choices under each other share their edges
    property real least: 0
    /// Another one was taken; not told for the one that is in use already
    signal taken(int index)

    currentIndex: -1
    text: options[currentIndex]?.text ?? placeholder
    searchable: model.length > 8
    implicitWidth: Math.max(least, Math.min(most, implicitContentWidth + leftPadding + rightPadding))
    listWidth: Math.min(360, options.reduce((most, o) => Math.max(most, metrics.advanceWidth(o.text) + (o.detail ? metrics.advanceWidth(o.detail) + Theme.space4 : 0) + 6 * Theme.space3), least))
    FontMetrics { id: metrics; font.family: Theme.sans; font.pixelSize: Theme.styles.body.pixelSize }

    /// The one in use before the press: `currentIndex` goes along with it at once
    property int held: -1
    onCurrentIndexChanged: Qt.callLater(() => held = currentIndex)
    onActivated: index => { if (index !== held) taken(index) }

    // Opened with the keys, it has their ring again once the list is gone
    property bool keys: false
    onVisualFocusChanged: if (visualFocus) keys = true
    onPressed: if (hovered) keys = false
    onActiveFocusChanged: if (activeFocus && keys) focusReason = Qt.TabFocusReason

    // Down walks on to the next control, as everywhere on a page; Return and Space open the list
    Keys.forwardTo: [walk]
    Item {
        id: walk
        Keys.onDownPressed: event => {
            const next = root.nextItemInFocusChain(true)
            event.accepted = true
            // The last one of the page is the end
            if (next && next.mapToItem(root, 0, 0).y > 0) next.forceActiveFocus(Qt.TabFocusReason)
        }
    }
}

// A labelled value with its bar (ApPanel).
import QtQuick

Item {
    id: meter
    property string text
    property string value
    property real share: 0
    height: ApStyle.px(44)
    ApText { color: ApStyle.inkSoft; size: 19; text: meter.text }
    ApText { anchors.right: parent.right; color: ApStyle.cardInk; size: 19; font.weight: Font.Bold; text: meter.value }
    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: ApStyle.px(10)
        color: ApStyle.paperDeep
        Rectangle { width: parent.width * Math.max(0, Math.min(1, meter.share)); height: parent.height; color: meter.share > 0.9 ? ApStyle.orange : ApStyle.blue; Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutQuad } } }
    }
}

// The one container of the slides of Aperture: the rounded card of their "FACT:" notes, a pale
// glass with a light inner edge and a soft shadow, what it holds set in from its edge.
//   ApFactCard { width: 400; Column { width: parent.width; … } }
import QtQuick
import QtQuick.Effects

Item {
    id: fact

    default property alias content: inside.data
    readonly property real pad: ApStyle.px(22)

    implicitHeight: inside.childrenRect.height + 2 * pad
    Rectangle {
        anchors.fill: parent
        radius: ApStyle.cardRound
        color: ApStyle.card
        border.width: Math.max(1, Math.round(2 * ApStyle.u))
        border.color: ApStyle.cardEdge
        layer.enabled: fact.visible
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: Qt.rgba(0.12, 0.125, 0.157, 0.18)
            shadowVerticalOffset: ApStyle.px(4)
            shadowHorizontalOffset: 0
            shadowBlur: 0.55
            autoPaddingEnabled: true
        }
    }
    Item {
        id: inside
        x: fact.pad
        y: fact.pad
        width: fact.width - 2 * fact.pad
        height: fact.height - 2 * fact.pad
    }
}

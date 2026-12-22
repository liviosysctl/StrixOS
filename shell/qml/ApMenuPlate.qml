// The plate under a menu of Aperture (ApPanel).
import QtQuick
import QtQuick.Effects

Rectangle {
    color: Qt.rgba(0.945, 0.95, 0.96, 0.97)
    radius: ApStyle.px(6)
    border.width: ApStyle.line
    border.color: ApStyle.cardEdge
    layer.enabled: true
    layer.effect: MultiEffect { shadowEnabled: true; shadowColor: Qt.rgba(0.1, 0.1, 0.14, 0.35); shadowVerticalOffset: ApStyle.px(6); shadowBlur: 0.8; autoPaddingEnabled: true }
}

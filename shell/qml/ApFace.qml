// The face of one of the staff (ApContent, the note of the staff and its slide). Alive (`live`),
// the figure itself and nothing around it: a core in three dimensions, looking around
// (ApCore3D). Else the picture of this voice in this mood (import.sh icons of ApertureAssets),
// round and in a slate rim as a thing the slides single out stands on its plate; without a
// picture the icon of the design system on that plate.
//   ApFace { ap: model; channel: "anger"; size: ApStyle.px(120); live: true }
import QtQuick
import QtQuick.Effects
import Aperture

Item {
    id: face

    /// The model of Aperture (ApModel): the pictures and the figure
    required property var ap
    property string channel: "glados"
    property real size: ApStyle.px(120)
    /// The figure itself, alive: only for the one that is large on the slide
    property bool live: false
    /// The stage reads a line of this one aloud now
    property bool said: false

    readonly property string mood: ap.moodOf(channel)
    readonly property url own: ap.iconOf(channel, mood)
    readonly property bool isCore: ["wheatley", "anxiety", "anger", "morality", "curiosity", "space", "adventure"].indexOf(channel) >= 0
    readonly property bool solid: figure.status === Loader.Ready && figure.item !== null && figure.item.ready

    width: size
    height: size

    // The plate of the slides: pale, with a light rim and a soft shadow
    Rectangle {
        visible: !face.live
        anchors.centerIn: parent
        width: face.size
        height: width
        radius: width / 2
        antialiasing: true
        color: ApStyle.card
        border.width: Math.max(1, Math.round(2 * ApStyle.u))
        border.color: ApStyle.cardEdge
        layer.enabled: visible
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: Qt.rgba(0.12, 0.125, 0.157, 0.18)
            shadowVerticalOffset: ApStyle.px(3)
            shadowBlur: 0.5
            autoPaddingEnabled: true
        }
    }
    // It rings while its line is spoken
    Rectangle {
        property real grow: 0
        anchors.centerIn: parent
        width: face.size * (1 + grow * 0.24)
        height: width
        radius: width / 2
        antialiasing: true
        color: "transparent"
        border.width: ApStyle.leader
        border.color: ApStyle.blue
        visible: face.said
        opacity: (1 - grow) * 0.8
        NumberAnimation on grow { running: face.said && face.visible && !ApStyle.calm; loops: Animation.Infinite; from: 0; to: 1; duration: 1100; easing.type: Easing.OutCubic }
    }
    // The picture brings its own ground: cut round, so that it is a window and not a photograph
    Item {
        id: window
        visible: face.own.toString() !== "" && !face.solid
        anchors.fill: parent
        layer.enabled: visible && !face.live
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: round
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }
        Image {
            anchors.fill: parent
            source: window.visible ? face.own : ""
            asynchronous: true
            fillMode: Image.PreserveAspectFit
            sourceSize: Qt.size(512, 512)
            mipmap: true
            // Her picture is cut off within its own ground, left and at the top: a little
            // nearer, and the cut lies outside the window
            transform: Scale { origin.x: face.size * 0.6; origin.y: face.size * 0.75; xScale: face.channel === "glados" ? 1.2 : 1; yScale: xScale }
        }
    }
    Item {
        id: round
        visible: false
        anchors.fill: parent
        layer.enabled: window.layer.enabled
        Rectangle { anchors.fill: parent; radius: width / 2; antialiasing: true }
    }
    Rectangle {
        visible: window.visible && !face.live
        anchors.fill: parent
        radius: width / 2
        antialiasing: true
        color: "transparent"
        border.width: Math.max(2, face.size * 0.018)
        border.color: ApStyle.slate
    }
    Loader {
        id: figure
        asynchronous: true
        anchors.centerIn: parent
        width: face.size * 1.16
        height: width
        active: face.live && face.isCore && face.ap.coreModel !== "" && ApStage.wave >= 3
        visible: face.solid
        opacity: status === Loader.Ready ? 1 : 0
        scale: status === Loader.Ready ? 1 : 0.94
        Behavior on opacity { NumberAnimation { duration: ApStyle.ms(380); easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: ApStyle.ms(420); easing.type: Easing.OutCubic } }
        // Qt Quick 3D may be missing: then the picture stays
        source: active ? Qt.resolvedUrl("ApCore3D.qml") : ""
        onLoaded: { item.portrait = true; item.model = face.ap.coreModel }
    }
    Binding { target: figure.item; property: "tint"; value: ApStyle.eye(face.channel); when: figure.status === Loader.Ready }
    Binding { target: figure.item; property: "speaking"; value: face.said; when: figure.status === Loader.Ready }
    Binding { target: figure.item; property: "who"; value: face.channel; when: figure.status === Loader.Ready }
    // Without a picture
    Core {
        visible: face.own.toString() === "" && !face.solid
        anchors.centerIn: parent
        persona: face.ap.personas[face.channel] || "glados"
        size: face.size * 0.66
        face: face.mood === "alert" ? "alarmed" : face.mood === "pleased" ? "pleased" : face.channel === "morality" ? "sceptical" : ""
        mode: face.said ? "speaking" : "idle"
    }
}

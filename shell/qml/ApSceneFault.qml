// A machine of the building that is down says so itself, once on the slide (ApScene): a fine
// orange ring spreading on the floor around its box, and a note in the free ground over the
// building, its name in the orange of the fault and the incident that is open for it, with a
// leader dropping straight to the lamp on it.
import QtQuick

Item {
    id: fault

    /// The ApScene it belongs to
    required property var drawing
    /// The machine that is down
    property string name: ""
    /// The machine the stage speaks of: its own note stands there then, and this one goes
    property string marked: ""
    /// The machine the slide already tells of over the building
    property string told: ""
    /// What the note keeps clear of besides what the sheet names, in the slide's coordinates
    property alias others: place.others
    readonly property var seat: drawing.seatOf(name)
    readonly property point tip: drawing.tipOf(seat, true, place.above)
    readonly property point foot: seat ? drawing.at(seat.u + 0.5, seat.v + 0.5, 0) : Qt.point(0, 0)
    readonly property rect spot: place.spot
    readonly property var incident: drawing.ap.incidents.find(i => (i.title || "").indexOf(fault.name) >= 0) || null

    ApPlace {
        id: place
        scene: fault.drawing
        box: fault.seat
        wide: Math.max(ApStyle.px(150), Math.min(ApStyle.px(300), Math.max(lead.implicitWidth, body.implicitWidth)))
        high: lead.implicitHeight + (body.visible ? body.implicitHeight : 0)
    }

    // Not before the building stands: its place is the building's; and not while a note is
    // carried, when the building may be on its way elsewhere
    opacity: seat === null || (marked !== "" && marked === name) || (told !== "" && told === name) || !(drawing.shown || drawing.flat) || drawing.quiet ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: ApStyle.ms(200) } }
    Rectangle {
        id: alarm
        // In three dimensions it lies on the floor itself (ApScene3D)
        visible: fault.drawing.flat
        property real grow: 0
        readonly property real r: fault.drawing.plan.k * (0.75 + grow * 0.7)
        x: fault.foot.x - width / 2
        y: fault.foot.y - height / 2
        width: 2 * r * fault.drawing.fall.ux * 1.414
        height: 2 * r * fault.drawing.fall.uy * 1.414
        radius: height / 2
        color: "transparent"
        border.width: ApStyle.leader
        border.color: ApStyle.orange
        opacity: (1 - grow) * 0.9
        NumberAnimation on grow { running: fault.drawing.live && alarm.visible && !ApStyle.calm; loops: Animation.Infinite; from: 0; to: 1; duration: 1800; easing.type: Easing.OutCubic }
    }
    // Straight down from under its words to the lamp over the box, or up to its foot from under the
    // building, ending in a dot there
    Item {
        visible: place.straight
        x: fault.tip.x
        readonly property real from: place.above ? fault.spot.y + fault.spot.height + ApStyle.px(6) : fault.spot.y - ApStyle.px(6)
        Rectangle { x: -width / 2; y: Math.min(parent.from, fault.tip.y); width: ApStyle.leader; height: Math.abs(fault.tip.y - parent.from); antialiasing: true; color: ApStyle.rule }
        Rectangle { x: -width / 2; y: fault.tip.y - height / 2; width: ApStyle.dot; height: width; radius: width / 2; antialiasing: true; color: ApStyle.rule }
    }
    ApPost { visible: !place.straight; from: fault.tip; to: fault.spot }
    Column {
        x: fault.spot.x
        y: fault.spot.y
        Behavior on x { NumberAnimation { duration: ApStyle.ms(240); easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: ApStyle.ms(240); easing.type: Easing.OutCubic } }
        ApText { id: lead; kind: "lead"; size: 23; elide: Text.ElideNone; color: ApStyle.orangeText; text: ApStyle.whole(fault.name) + " is down" }
        ApText {
            id: body
            visible: fault.incident !== null
            size: 19
            elide: Text.ElideNone
            text: !fault.incident ? "" : (fault.incident.key || "Incident")
                + (fault.incident.created_at ? ", since " + Qt.formatDateTime(new Date(fault.incident.created_at), "HH:mm") : "") + "."
        }
    }
}

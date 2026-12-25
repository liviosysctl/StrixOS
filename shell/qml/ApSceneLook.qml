// What the machine under the pointer is (ApScene): its name, where it stands in the network and
// how it is, in the free ground over the building with a leader to its box, as a fault says so
// (ApSceneFault). So it covers none of the machines beside the one that is pointed at.
import QtQuick

Item {
    id: look

    /// The ApScene it belongs to
    required property var drawing
    /// What it keeps clear of besides what the sheet names, in the slide's coordinates
    property alias others: place.others
    /// The machine under the pointer; it stays for a moment after the pointer has left, so the
    /// words do not vanish while they fade
    property string name: ""
    readonly property string pointed: drawing.pointed
    onPointedChanged: if (pointed !== "") name = pointed
    readonly property var box: name !== "" ? drawing.boxes.find(b => b.name === name) || null : null
    readonly property var seat: box ? drawing.seatOf(name) : null
    readonly property point tip: drawing.tipOf(seat, true, place.above)
    readonly property bool shows: pointed !== "" && seat !== null && !drawing.quiet && drawing.chosen === ""
    readonly property var mon: box ? box.asset.monitoring || null : null
    function percent(v) { return v === null || v === undefined ? "unknown" : Math.round(v) + " %" }

    ApPlace {
        id: place
        scene: look.drawing
        box: look.seat
        wide: Math.max(ApStyle.px(150), lead.implicitWidth, where.implicitWidth, how.implicitWidth)
        high: words.implicitHeight
    }

    visible: opacity > 0
    opacity: shows ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: ApStyle.ms(120) } }
    Item {
        visible: place.straight
        x: look.tip.x
        readonly property real from: place.above ? place.spot.y + place.spot.height + ApStyle.px(6) : place.spot.y - ApStyle.px(6)
        Rectangle { x: -width / 2; y: Math.min(parent.from, look.tip.y); width: ApStyle.leader; height: Math.abs(look.tip.y - parent.from); antialiasing: true; color: ApStyle.rule }
        Rectangle { x: -width / 2; y: look.tip.y - height / 2; width: ApStyle.dot; height: width; radius: width / 2; antialiasing: true; color: ApStyle.rule }
    }
    ApPost { visible: !place.straight; from: look.tip; to: place.spot }
    Column {
        id: words
        x: place.spot.x
        y: place.spot.y
        ApText { id: lead; kind: "lead"; size: 23; elide: Text.ElideNone; text: ApStyle.whole(look.name) }
        ApText {
            id: where
            size: 19
            elide: Text.ElideNone
            visible: text !== ""
            text: look.box && look.box.asset.data ? [look.box.asset.data.vlan, look.box.asset.data.address].filter(v => !!v).join(", ") : ""
        }
        ApText {
            id: how
            size: 19
            elide: Text.ElideNone
            text: !look.box ? "" : look.box.asset.status === "planned" ? "Planned." : !look.mon ? "Not watched."
                : look.mon.status !== "up" ? "It is " + look.mon.status + "."
                : "Processor " + look.percent(look.mon.cpu) + ", memory " + look.percent(look.mon.memory) + ", disk " + look.percent(look.mon.disk) + "."
        }
    }
}

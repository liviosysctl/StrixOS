// The machines of the lab as a slide of their own (ApContent), as the legend of a drawing: what
// is down first, then every machine, room by room as the building shows them, each room under
// its number in a ring. What a machine is at stands under three heads, with a fine bar under
// each number, so that a full one is seen before it is read; only what is down is orange.
import QtQuick

ApFleetBase {
    id: slide

    readonly property int columns: width > ApStyle.px(1500) ? 3 : 2
    readonly property real gutter: ApStyle.px(76)
    readonly property real columnWide: (width - (columns - 1) * gutter) / columns
    /// The room of one reading, and the space between two
    readonly property real reading: ApStyle.px(columnWide > ApStyle.px(520) ? 82 : 66)
    readonly property real readingGap: ApStyle.px(18)
    function readingX(i) { return columnWide - (3 - i) * reading - (2 - i) * readingGap }
    /// How high a room is, in lines: its name, its machines and the space over the next
    function lines(w) { return w.machines.length + 1.6 }
    /// The rooms in columns of about the same height; a room is not split
    readonly property var sides: {
        let most = Math.max(0, ...wards.map(lines))
        const fill = limit => {
            const out = [[]]
            let sum = 0
            for (const w of wards) {
                if (sum > 0 && sum + lines(w) > limit) { out.push([]); sum = 0 }
                out[out.length - 1].push(w)
                sum += lines(w)
            }
            return out
        }
        while (fill(most).length > columns) most += 0.5
        return fill(most)
    }
    readonly property real tallest: Math.max(1, ...sides.map(s => s.reduce((sum, w) => sum + lines(w), 0)))
    /// As far apart as the slide has room for
    readonly property real pitch: Math.max(ApStyle.px(29), Math.min(ApStyle.px(42), (height - scroll.y) / tallest))
    readonly property real size: Math.min(20, pitch / ApStyle.u * 0.5 + 1)

    implicitHeight: fits

    ApHead { id: head; note: slide; leadSize: 38; size: 23; lead: slide.leadWords; said: slide.saidWords }
    // The incidents that are open
    Flow {
        id: incidents
        y: head.height + ApStyle.px(8)
        width: parent.width
        height: ap.incidents.length > 0 ? implicitHeight : 0
        spacing: ApStyle.px(40)
        Repeater {
            model: slide.ap.incidents
            ApNote {
                required property var modelData
                width: Math.min(implicitWidth + 1, slide.width)
                leadSize: 26
                size: 20
                tone: ApStyle.orangeText
                lead: modelData.title
                said: modelData.key + (modelData.created_at ? ", since " + Qt.formatDateTime(new Date(modelData.created_at), new Date(modelData.created_at).getTime() >= slide.dayStart ? "HH:mm" : "d MMMM, HH:mm") : "") + "."
            }
        }
    }
    ApScroll {
        id: scroll
        y: incidents.y + incidents.height + ApStyle.px(slide.ap.incidents.length > 0 ? 24 : 16)
        width: parent.width
        height: slide.height - y
        contentHeight: table.height
        Row {
            id: table
            spacing: slide.gutter
            Repeater {
                model: slide.sides
                Column {
                    id: side
                    required property var modelData
                    width: slide.columnWide
                    Repeater {
                        model: side.modelData
                        Column {
                            id: ward
                            required property var modelData
                            required property int index
                            width: side.width
                            bottomPadding: slide.pitch * 0.6
                            Item {
                                width: parent.width
                                height: slide.pitch
                                ApRing { id: mark; anchors.verticalCenter: name.verticalCenter; size: 24; number: ward.modelData.number }
                                ApText { id: name; x: ApStyle.px(36); y: Math.round((parent.height - height) / 2) - ApStyle.px(2); kind: "lead"; size: 23; text: ward.modelData.name }
                                Repeater {
                                    model: ward.index === 0 ? ["processor", "memory", "disk"] : []
                                    ApText {
                                        required property string modelData
                                        required property int index
                                        x: slide.readingX(index) + slide.reading - width
                                        anchors.baseline: name.baseline
                                        elide: Text.ElideNone
                                        kind: "legal"
                                        size: 15
                                        color: ApStyle.inkSoft
                                        text: modelData
                                    }
                                }
                            }
                            Repeater {
                                model: ward.modelData.machines.slice().sort((a, b) => (slide.state(b) === "down" ? 1 : 0) - (slide.state(a) === "down" ? 1 : 0))
                                Entry { required property var modelData; machine: modelData }
                            }
                        }
                    }
                }
            }
        }
    }

    // A machine: its name, its address, and what it is at, or why that is not known
    component Entry: Item {
        id: entry
        property var machine
        readonly property var m: machine.monitoring
        readonly property string at: slide.state(machine)
        readonly property bool down: at === "down"
        width: slide.columnWide
        height: slide.pitch
        ApText {
            id: called
            x: ApStyle.px(36)
            y: ApStyle.px(3)
            size: slide.size
            font.weight: entry.down ? Font.Bold : Font.Normal
            color: entry.down ? ApStyle.orangeText : ApStyle.ink
            text: slide.short(entry.machine)
        }
        ApText {
            x: ApStyle.px(36) + Math.max(ApStyle.px(96), called.width + ApStyle.px(14))
            anchors.baseline: called.baseline
            visible: x + width < slide.readingX(0) - ApStyle.px(10)
            kind: "small"
            size: slide.size * 0.8
            color: ApStyle.inkSoft
            text: (entry.machine.data && entry.machine.data.address) || ""
        }
        Repeater {
            model: entry.at === "up" ? [entry.m.cpu, entry.m.memory, entry.m.disk] : []
            Item {
                id: value
                required property var modelData
                required property int index
                readonly property bool known: modelData !== null && modelData !== undefined
                x: slide.readingX(index)
                width: slide.reading
                height: entry.height
                ApText {
                    id: number
                    anchors.right: parent.right
                    y: called.y
                    size: slide.size * 0.9
                    elide: Text.ElideNone
                    font.weight: value.known && value.modelData >= 85 ? Font.Bold : Font.Normal
                    text: value.known ? Math.round(value.modelData) + " %" : "–"
                }
                Rectangle {
                    id: whole
                    visible: value.known
                    y: Math.min(parent.height - height - ApStyle.px(3), number.y + number.height + ApStyle.px(1))
                    width: parent.width
                    height: Math.max(2, ApStyle.px(3))
                    color: ApStyle.alpha(ApStyle.ink, 0.13)
                    Rectangle { width: Math.round(parent.width * Math.max(0, Math.min(100, value.modelData || 0)) / 100); height: parent.height; color: ApStyle.theme }
                }
            }
        }
        ApText {
            visible: entry.at !== "up"
            anchors.right: parent.right
            anchors.baseline: called.baseline
            size: slide.size * 0.9
            font.weight: entry.down ? Font.Bold : Font.Normal
            color: entry.down ? ApStyle.orangeText : ApStyle.inkSoft
            text: entry.at === "down" || entry.at === "planned" ? entry.at : entry.m ? entry.m.status : "not watched"
        }
    }
}

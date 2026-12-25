// A note of Aperture's slide in full (ApSheet): a slide of its own over the slide, under the same
// bezel, with the mark top left, what the note shows drawn large, and the title block of its
// programme at the foot. It grows out of its note and shrinks back into it. Its key is stamped
// into the bezel (ApFoot).
import QtQuick

Item {
    id: full

    required property var sheet
    readonly property var ap: sheet.ap
    /// 0 while there is none, 1 while it covers the slide
    property real value: full.ap.expanded !== "" ? 1 : 0
    Behavior on value {
        NumberAnimation {
            duration: ApStyle.ms(full.ap.expanded !== "" ? 360 : 260)
            easing.type: full.ap.expanded !== "" ? Easing.OutCubic : Easing.InCubic
        }
    }
    visible: value > 0

    /// The note it shows, kept while it shrinks back, and where that note stood
    property string showing: ""
    property rect from: Qt.rect(0, 0, 0, 0)
    readonly property var spec: full.ap.specOf(full.showing)
    Connections {
        target: full.ap
        function onExpandedChanged() {
            if (full.ap.expanded === "") return
            full.showing = full.ap.expanded
            full.from = full.sheet.rectOf(full.ap.expanded) || full.area
        }
    }
    // The note was taken away meanwhile: there is nothing to show
    onSpecChanged: if (!full.spec && full.ap.expanded !== "") full.ap.expanded = ""

    /// What it shows stands on all columns of the grid, between the mark and the title block
    readonly property rect area: Qt.rect(sheet.grid.left, ApStyle.px(150), sheet.grid.width, ApStyle.px(740))

    /// The detail is a slide of its own, with the title block of its programme
    readonly property var programme: ({
        facility: { title: "Machine Inventory Initiative", name: "THE FLEET",
            legal: "Every machine of the house, room by room, with what it is at. Readings are taken by the monitoring and may not be used as evidence." },
        todos: { title: "Obligation Fulfilment Programme", name: "THE WAY OUT",
            legal: "Every open to-do, and the line to add one. A to-do ticked off is gone for good, as is the time it took." },
        today: { title: "Temporal Allocation Schedule", name: "THE WEEK",
            legal: "Today and the six days after it, as the calendar has them. Appointments are binding." },
        system: { title: "Workstation Wellness Survey", name: sheet.machine !== "" ? sheet.machine : "THIS MACHINE",
            legal: "This machine taken apart: what it holds, what it uses and how long it has run without complaint." },
        staff: { title: "Personnel Communications Record", name: "THE STAFF",
            legal: "Every message of the staff. A message read is taken off the record and cannot be unread." }
    })
    readonly property var told: full.programme[full.spec ? full.spec.kind : ""]
        || { title: (full.spec && full.spec.title) || "A plate", name: "GLaDOS", legal: "A plate GLaDOS put on the slide, and the rows it shows." }

    ApGround { anchors.fill: parent; opacity: full.value }
    // Beside what it shows a press leads back to the slide
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: full.ap.expanded = ""; onWheel: wheel => wheel.accepted = true }

    ApMark {
        x: full.sheet.grid.left
        y: ApStyle.px(48)
        height: ApStyle.px(74)
        width: implicitWidth
        opacity: full.value
    }
    ApTitleBlock {
        readonly property var home: full.sheet.cells(7, 7, 5, 1)
        x: home.x
        width: home.width
        y: full.sheet.titleFoot - height
        opacity: Math.max(0, (full.value - 0.5) / 0.5)
        title: full.told.title
        legal: full.told.legal
        name: full.told.name
    }
    // What it shows is laid out once at its full size and only scaled on the way, so nothing
    // reflows while it grows
    Loader {
        id: shown
        readonly property real small: full.area.width > 0 ? Math.max(0.2, full.from.width / full.area.width) : 1
        x: full.from.x + (full.area.x - full.from.x) * full.value
        y: full.from.y + (full.area.y - full.from.y) * full.value
        width: full.area.width
        height: full.area.height
        transformOrigin: Item.TopLeft
        scale: small + (1 - small) * full.value
        opacity: Math.max(0, (full.value - 0.35) / 0.65)
        active: full.spec !== null && full.visible
        sourceComponent: ApContent {
            ap: full.ap
            tile: Object.assign({}, full.spec, { w: 12, h: 8 })
            detail: true
        }
        MouseArea { anchors.fill: parent; z: -1; onClicked: {} }
    }
}

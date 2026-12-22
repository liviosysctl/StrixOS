// A plate GLaDOS put on Aperture's slide (board_put), as a note and as its own slide
// (ApContent): list, days, item, search, staff or a text. Its rows are fetched for it.
import QtQuick

ApNoteBase {
    id: plate

    readonly property var what: tile.plate
    readonly property bool written: !!what && (what.kind === "text" || what.kind === "item")
    readonly property real pitch: ApStyle.px(detail ? 38 : 32)
    readonly property int fits: detail ? 400 : Math.max(1, Math.floor((height - rows.y) / pitch))
    property var lines: []
    function load() { if (what) ap.plateRows(what, detail, rows => { if (plate) plate.lines = rows }) }
    Component.onCompleted: load()
    Connections {
        target: plate.ap
        function onRefreshed() { plate.load() }
    }

    implicitHeight: rows.y + rows.height + ApStyle.px(10)

    ApHead {
        id: head
        note: plate
        leadSize: plate.detail ? 34 : 27
        size: plate.detail ? 22 : 20
        lead: plate.tile.title || "A plate"
        said: !plate.written ? "" : plate.what.kind === "text" ? plate.what.arg : plate.lines.length > 0 ? (plate.lines[0].body || plate.lines[0].text) : ""
        height: plate.detail ? implicitHeight : Math.min(implicitHeight, plate.height)
        clip: !plate.detail
    }
    Column {
        id: rows
        y: plate.detail ? head.height + ApStyle.px(20) : head.foot
        width: plate.detail ? Math.min(parent.width, ApStyle.px(1100)) : parent.width
        Repeater {
            model: !plate.what || plate.written ? [] : plate.lines.slice(0, plate.fits)
            ApRow {
                required property var modelData
                height: plate.pitch
                size: plate.detail ? 21 : 20
                codeWidth: ApStyle.px(plate.detail ? 100 : 0)
                check: !!modelData.key && plate.what.kind === "list"
                code: modelData.code || ""
                text: modelData.text
                end: modelData.end || ""
                onTicked: { plate.ap.tick(modelData); plate.lines = plate.lines.filter(r => r.key !== modelData.key) }
            }
        }
        ApText {
            visible: !!plate.what && !plate.written && plate.lines.length === 0
            height: plate.pitch
            verticalAlignment: Text.AlignVCenter
            size: plate.detail ? 21 : 20
            color: ApStyle.inkSoft
            text: "Nothing here"
        }
    }
}

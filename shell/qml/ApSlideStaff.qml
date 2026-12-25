// What the staff has to say as a slide of its own (ApContent): the newest message large, under
// the face of who speaks, and the ones before it beside that, each with its face, the newest
// first. `Read` takes a message off the record, a press on what was written opens the talk about
// it. While the stage reads one aloud, its face rings.
import QtQuick

ApStaffBase {
    id: slide

    readonly property var first: all.length > 0 ? all[0] : null
    readonly property real newestWide: all.length > 1 ? Math.min(ApStyle.px(660), width * 0.4) : Math.min(ApStyle.px(900), width)
    function when(m) {
        if (!m || !m.created_at) return ""
        const at = new Date(m.created_at)
        return at.getTime() >= dayStart ? "At " + Qt.formatDateTime(at, "HH:mm") : at.getTime() >= dayStart - dayLong ? "Yesterday at " + Qt.formatDateTime(at, "HH:mm") : Qt.formatDateTime(at, "d MMMM, HH:mm")
    }

    implicitHeight: fits

    // The newest; with nobody, the Curiosity Core, dimmed, waiting
    ApFace {
        id: face
        ap: slide.ap
        size: Math.min(ApStyle.px(380), slide.height * 0.52)
        channel: slide.first ? slide.channelOf(slide.first) : "curiosity"
        said: slide.saidNow(slide.first)
        opacity: slide.first ? 1 : 0.5
        ApTalk { ap: slide.ap; message: slide.first }
    }
    ApNote {
        id: told
        y: face.height + ApStyle.px(20)
        width: slide.newestWide
        // A long one is set smaller rather than cut
        readonly property bool long: said.length > 260
        leadSize: long ? 32 : 40
        size: long ? 21 : 27
        lead: slide.first ? slide.nameOf(slide.first) + ":" : slide.signedIn ? "The staff" : "Signed out."
        said: slide.first ? (slide.first.text || "") : slide.signedIn ? "is quiet." : "Nobody reports."
        ApTalk { ap: slide.ap; message: slide.first }
    }
    Row {
        visible: slide.first !== null
        y: told.y + told.height + ApStyle.px(8)
        spacing: ApStyle.px(26)
        ApText { id: stamp; anchors.verticalCenter: parent.verticalCenter; kind: "legal"; size: 19; color: ApStyle.inkSoft; text: slide.when(slide.first) }
        ApButton { anchors.verticalCenter: parent.verticalCenter; size: 21; text: "Read"; onClicked: slide.ap.ack(slide.first) }
    }

    // The ones before
    ApScroll {
        x: slide.newestWide + ApStyle.px(90)
        width: slide.width - x
        height: slide.height
        contentHeight: before.height
        reach: ApStyle.px(24)
        Column {
            id: before
            width: parent.width
            spacing: ApStyle.px(26)
            Repeater {
                model: slide.all.slice(1)
                Item {
                    id: message
                    required property var modelData
                    width: before.width
                    height: Math.max(portrait.height, words.y + words.height + ApStyle.px(28))
                    ApFace { id: portrait; ap: slide.ap; size: ApStyle.px(132); channel: slide.channelOf(message.modelData); said: slide.saidNow(message.modelData); ApTalk { ap: slide.ap; message: message.modelData } }
                    ApNote {
                        id: words
                        x: portrait.width + ApStyle.px(28)
                        y: ApStyle.px(18)
                        width: parent.width - x - read.width - ApStyle.px(40)
                        leadSize: 29
                        size: 21
                        lead: slide.nameOf(message.modelData) + ":"
                        said: message.modelData.text || ""
                        ApTalk { ap: slide.ap; message: message.modelData }
                    }
                    ApText { x: words.x; y: words.y + words.height + ApStyle.px(3); kind: "legal"; size: 17; color: ApStyle.inkSoft; text: slide.when(message.modelData) }
                    ApButton { id: read; anchors.right: parent.right; y: words.y + ApStyle.px(4); size: 19; text: "Read"; onClicked: slide.ap.ack(message.modelData) }
                }
            }
        }
    }
}

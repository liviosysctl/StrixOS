// The staff on Aperture's slide (ApContent): who wrote last and when, under the rule what they
// wrote, beside it their face, and in the small print who spoke before. While the stage reads a
// line aloud, its face speaks. A press on what was written opens the talk about it.
import QtQuick

ApStaffBase {
    id: crew

    readonly property var first: all.length > 0 ? all[0] : null
    readonly property real ring: Math.min(ApStyle.px(136), Math.max(ApStyle.px(72), height - head.foot))
    /// Who spoke before, as a sentence: "Anger Core and Wheatley spoke before."
    readonly property string before: {
        const seen = []
        for (const m of all.slice(1)) if (seen.indexOf(nameOf(m)) < 0) seen.push(nameOf(m))
        if (seen.length === 0) return ""
        return listed(seen.length <= 3 ? seen : seen.slice(0, 2).concat([lower(words(seen.length - 2)) + " others"])) + " spoke before."
    }
    // The leader to the machine the message tells of, where it tells of one
    anchor: first ? Qt.point(0, head.rule) : Qt.point(-1, -1)
    ledge: head.width

    ApHead {
        id: head
        note: crew
        lead: crew.first ? crew.nameOf(crew.first) : crew.signedIn ? "The staff" : "Signed out."
        said: crew.first ? (crew.first.created_at ? "at " + crew.clock(crew.first.created_at) : "") : crew.signedIn ? "is quiet." : "Nobody reports."
    }
    ApText {
        id: told
        y: head.foot
        width: who.x - ApStyle.px(18)
        wrapMode: Text.WordWrap
        maximumLineCount: Math.max(1, Math.floor((crew.height - y - (stamp.visible ? stamp.height + ApStyle.px(6) : 0)) / ApStyle.px(25)))
        text: crew.first ? ApStyle.unwidowed(crew.first.text || "") : ""
        ApTalk { ap: crew.ap; message: crew.first }
    }
    ApText {
        id: stamp
        visible: crew.before !== ""
        y: told.y + told.height + ApStyle.px(6)
        width: told.width
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        kind: "legal"
        size: 15
        color: ApStyle.inkSoft
        text: ApStyle.unwidowed(crew.before)
    }
    // With nobody, the Curiosity Core, dimmed, waiting
    ApFace {
        id: who
        x: crew.width - width
        y: head.foot
        ap: crew.ap
        size: crew.ring
        live: true
        channel: crew.first ? crew.channelOf(crew.first) : "curiosity"
        said: crew.saidNow(crew.first)
        visible: crew.first !== null || crew.signedIn
        opacity: crew.first ? 1 : 0.45
        ApTalk { ap: crew.ap; message: crew.first }
    }
}

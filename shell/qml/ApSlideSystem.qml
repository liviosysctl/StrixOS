// This machine as a slide of its own (ApContent): lifted apart (ApProp3D), large in the middle,
// and around it what each part holds and uses, how long it has run and on what, each note with
// its leader to the part it is about.
import QtQuick

ApMachineBase {
    id: slide

    implicitHeight: fits

    ApHead { id: head; note: slide; leadSize: 38; size: 23; lead: "This machine"; said: slide.health }
    ApPropSlot {
        id: picture
        kind: "machine"
        height: slide.height
        width: height / seen.tall
        x: Math.round((slide.width - width) / 2)
    }
    Binding { target: picture.item; property: "shares"; value: slide.parts.map(p => p.value); when: picture.ready }
    Binding { target: picture.item; property: "live"; value: slide.ap.open; when: picture.ready }
    ApPropView { id: seen; kind: "machine"; width: picture.width; height: picture.height }

    // A note beside the picture, on the left of it or the right, with its leader level with its
    // first words
    component Part: Item {
        id: part
        property bool before: true
        property point to
        property alias lead: words.lead
        property alias said: words.said
        opacity: picture.stands ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: ApStyle.ms(240) } }
        readonly property real gap: Math.min(ApStyle.px(150), slide.width * 0.07)
        readonly property real wide: Math.min(ApStyle.px(360), (slide.width - picture.width) / 2 - gap)
        ApNote {
            id: words
            x: part.before ? picture.x - part.gap - part.wide : picture.x + picture.width + part.gap
            y: part.to.y - ApStyle.px(19)
            width: part.wide
            leadSize: 30
            size: 21
        }
        // How far the first line runs: a rich text only knows how wide it may be
        ApText { id: first; visible: false; kind: "lead"; size: 30; elide: Text.ElideNone; text: words.lead }
        FontMetrics { id: plain; font: words.font }
        readonly property real firstLine: {
            const space = plain.advanceWidth(" ")
            let at = first.implicitWidth + 2 * space
            for (const word of words.said.split(" ")) {
                const next = at + plain.advanceWidth(word)
                // One that nearly fits counts: the leader may begin late, but not in a word
                if (next > wide * 1.03) break
                at = next + space
            }
            return Math.min(at, wide)
        }
        ApWire {
            across: true
            from: Qt.point(part.before ? words.x + part.firstLine + ApStyle.px(14) : words.x - ApStyle.px(14), part.to.y)
            to: part.to
        }
    }
    function corner(i, side) { const p = seen.corner(i, side); return Qt.point(picture.x + p.x, picture.y + p.y) }
    Part {
        to: slide.corner(0, -1)
        lead: "Processor " + slide.percent(slide.parts[0].value)
        said: slide.ap.cores > 0 ? "on " + slide.ap.cores + " cores. The load of the last minute was " + slide.ap.loadAverage.toFixed(2) + "." : ""
    }
    Part {
        before: false
        to: slide.corner(1, 1)
        lead: "Memory " + slide.percent(slide.parts[1].value)
        said: slide.ap.memTotal > 0 ? slide.gib(slide.ap.memUsed) + " of " + slide.gib(slide.ap.memTotal) + " GiB are in use."
            + (slide.ap.swapTotal > 0 ? " Of the swap, " + slide.gib(slide.ap.swapUsed) + " of " + slide.gib(slide.ap.swapTotal) + " GiB." : "") : ""
    }
    Part {
        to: slide.corner(2, -1)
        lead: "Disk " + slide.percent(slide.parts[2].value)
        said: slide.ap.diskTotal > 0 ? slide.gib(slide.ap.diskUsed) + " of " + slide.gib(slide.ap.diskTotal) + " GiB are taken, "
            + slide.gib(Math.max(0, slide.ap.diskTotal - slide.ap.diskUsed)) + " are free." : ""
    }
    Part {
        visible: slide.ap.upSeconds > 0
        before: false
        to: { const p = seen.project(Qt.vector3d(75, -20, -30)); return Qt.point(picture.x + p.x, picture.y + p.y) }
        lead: "Running"
        said: "for " + slide.span(slide.ap.upSeconds) + (slide.ap.kernel !== "" ? ", on Linux " + slide.ap.kernel : "") + "."
    }
}

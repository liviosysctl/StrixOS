// The ground of a dialog of Aperture (ApPanel), as Portal 2 lays its menus: square tiles of the
// test chambers, a row of them as long as the title needs, and under it the rows of the body,
// which are longer. With the tiles of the owner's own game (ApertureAssets, ui.sh) it is their
// pictures; without them a pale plate with the same joints.
//   ApTiles { columns: 8; rows: 5; head: 4; tile: 70 }
import QtQuick

Item {
    id: ground

    property int columns: 8
    /// The rows of the body, without the one of the title
    property int rows: 5
    /// How many tiles the title takes
    property int head: 4
    property real tile: ApStyle.px(70)

    width: columns * tile
    height: (rows + 1) * tile

    /// The picture for the tile in column c of row r (0 is the title), or nothing outside
    function part(c, r) {
        const last = ground.columns - 1
        if (r === 0) return c >= ground.head ? "" : c === 0 ? "tl" : c === ground.head - 1 ? "tr" : "t"
        if (r === ground.rows) return c === 0 ? "bl" : c === last ? "br" : "b"
        if (r === 1 && c >= ground.head - 1) return ground.head > last ? (c === last ? "r" : "c") : c === ground.head - 1 ? "inner" : c === last ? "tr" : "t"
        return c === 0 ? "l" : c === last ? "r" : "c"
    }
    Repeater {
        model: ground.columns * (ground.rows + 1)
        Item {
            id: one
            required property int index
            readonly property int c: index % ground.columns
            readonly property int r: Math.floor(index / ground.columns)
            readonly property string name: ground.part(c, r)
            x: c * ground.tile
            y: r * ground.tile
            width: ground.tile
            height: ground.tile
            Image {
                anchors.fill: parent
                visible: ApStyle.tiled
                source: ApStyle.tiled && one.name !== "" ? ApStyle.picture("tile-" + one.name) : ""
                smooth: true
                mipmap: true
            }
            Rectangle {
                anchors.fill: parent
                visible: !ApStyle.tiled && one.name !== ""
                color: "#d9d9d9"
                Rectangle { anchors.right: parent.right; width: ApStyle.line; height: parent.height; color: "#bcbcbc" }
                Rectangle { anchors.bottom: parent.bottom; height: ApStyle.line; width: parent.width; color: "#bcbcbc" }
            }
        }
    }
}

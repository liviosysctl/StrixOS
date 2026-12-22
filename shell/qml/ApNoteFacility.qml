// The facility on Aperture's slide (ApContent): how many machines in how many networks, and how
// many of them run. The building in the middle of the slide is its picture, and which machine
// is down the slide says once, over the building (ApScene).
import QtQuick

ApFleetBase {
    id: plant

    // The leader to the building begins at the rule under its words
    anchor: count > 0 ? Qt.point(0, head.rule) : Qt.point(-1, -1)
    ledge: head.width

    ApHead { id: head; note: plant; lead: plant.leadWords; said: plant.saidWords }
}

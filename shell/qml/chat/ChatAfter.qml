// What can be done with an answer, under the last one and under the one the pointer is on.
import QtQuick
import Strix

Row {
    id: root
    component Act: IconButton {
        id: act
        property string says
        Accessible.name: says
        ToolTip { text: act.says; visible: act.hovered }
    }
    Act { iconName: "copy"; says: "Copy" }
    Act { iconName: "refresh-cw"; says: "Answer again" }
    Act { iconName: "check"; says: "Make a to-do of it" }
    Act { iconName: "calendar"; says: "Make an event of it" }
    Act { iconName: "file"; says: "Keep it as a note" }
    Act { iconName: "message-square"; says: "Ask something on the side" }
}

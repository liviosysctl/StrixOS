// A symbol of the chat that is pressed, with its name and its key when the pointer rests on it.
import QtQuick
import Strix
import ".."

IconButton {
    id: root

    property string says
    property string keys: ""
    /// Its menu is open, so the name would only lie over it
    property bool open: false
    Accessible.name: root.says
    Hint { of: root; text: root.says; keys: root.keys }
}

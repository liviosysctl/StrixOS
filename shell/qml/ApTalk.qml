// Where a message of the staff stands on Aperture's slide: a press on it opens the talk about it in
// the chat, where it is answered.
//   ApText { text: message.text; ApTalk { ap: model; message: message } }
import QtQuick

Item {
    id: talk

    required property var ap
    /// The message (ApModel.staff), or null
    property var message: null

    anchors.fill: parent
    enabled: message !== null
    TapHandler { onTapped: talk.ap.answer(talk.message) }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
}

// GLaDOS's own note on Aperture's slide (ApSheet), in the row under her, as every speaking thing
// on the slides has its words beside it: her greeting as its first words, after it what she
// thinks matters now (ApModel.hint), on the rule every note stands on.
import QtQuick

Item {
    id: voice

    required property var ap
    height: rule.y + rule.height

    ApNote {
        id: words
        width: parent.width
        lead: voice.ap.greeting
        said: voice.ap.hint
    }
    ApRule { id: rule; y: words.height + ApStyle.px(5); width: parent.width }
}

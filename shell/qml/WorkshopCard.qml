// One card that waits: a yes or no, a key, a question, or something to look at. Once answered it says so.
pragma ComponentBehavior: Bound
import QtQuick
import Strix
import "WorkshopWords.js" as Words

Column {
    id: root
    /// As the helper gives it: { id, at, ask: { kind, title, … }, answer }
    property var card: null
    readonly property var of: card?.ask ?? ({})
    /// What was answered, empty while it waits
    readonly property string said: card?.answer?.word ?? ""
    /// The answer is on its way: the password is asked for, or the keyring takes the key
    property bool begun: false
    readonly property bool sent: begun || card?.pressed === true
    property string error: ""
    property bool wrong: false
    readonly property string id: card?.id ?? ""
    onIdChanged: { begun = false; wrong = false; error = ""; key.field.clear(); why.field.clear() }

    function send(what) {
        const id = root.id
        begun = true
        error = ""
        WorkshopStore.request(Object.assign({ card: id }, what), () => { if (root.id === id) { root.begun = false; root.wrong = false } }, text => { if (root.id === id) { root.begun = false; root.error = text } else WorkshopStore.failed(text) })
    }
    function answer(word) { send({ do: "answer", word: word, why: why.field.text.trim() }) }
    function keep() {
        send({ do: "key", value: key.field.text })
        // It is not kept here for a moment longer
        key.field.clear()
    }

    readonly property var facts: of.kind === "yes" ? [["Changes", of.changes], ["You will notice", of.notice], ["Checked", of.checked], ["Way back", of.back]] : of.kind === "key" ? [["What it is", of.what], ["Made at", of.made], ["Goes to", of.goes], ["Kept as", of.name + (card.there ? ". There is a key of this name already, and this one takes its place" : "")]] : []

    spacing: Theme.space4

    Row {
        spacing: Theme.space2
        Person { visible: !!root.of.from; anchors.verticalCenter: parent.verticalCenter; name: root.of.from ?? ""; bot: true }
        Label { text: root.card ? Words.when(root.card.at, WorkshopStore.now) : ""; textStyle: "caption"; color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
    }
    Label { width: parent.width; text: root.of.title ?? ""; textStyle: "title"; wrapMode: Text.WordWrap }
    Label { width: parent.width; visible: text !== ""; text: root.of.text ?? ""; wrapMode: Text.WordWrap }

    // The four lines of a yes, and what a key is for
    Column {
        width: parent.width
        visible: root.facts.length > 0
        Repeater {
            model: root.facts
            Item {
                id: fact
                required property var modelData
                required property int index
                width: parent.width
                height: value.height + 2 * Theme.space3 - 2
                Rectangle { visible: fact.index > 0; width: parent.width; height: Theme.lineHair; color: Theme.rowLine }
                Label { y: Theme.space3 - 1; width: 136; text: fact.modelData[0]; color: Theme.textMuted }
                Label { id: value; x: 148; y: Theme.space3 - 1; width: parent.width - x; text: fact.modelData[1]; wrapMode: Text.WordWrap }
            }
        }
    }

    Column {
        width: parent.width
        visible: (root.of.commits ?? []).length > 0
        spacing: Theme.space1
        Label { text: "What is in it"; textStyle: "caption"; color: Theme.textFaint; height: 26 }
        Repeater {
            model: root.of.commits ?? []
            Item {
                id: commit
                required property var modelData
                width: parent.width
                height: 28
                Icon { name: "git-commit-horizontal"; color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
                Label { x: 30; anchors.verticalCenter: parent.verticalCenter; text: commit.modelData[0]; color: Theme.textMuted }
                Label { x: 148; width: parent.width - x; anchors.verticalCenter: parent.verticalCenter; text: commit.modelData[1]; elide: Text.ElideRight }
            }
        }
    }

    Column {
        width: parent.width
        spacing: Theme.space2
        visible: root.of.kind === "question"
        Repeater {
            model: root.of.options ?? []
            Card {
                id: option
                required property var modelData
                required property int index
                width: parent.width
                title: modelData.title + (modelData.recommended ? ", recommended" : "")
                text: modelData.note ?? ""
                interactive: root.said === "" && !root.sent
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: title
                Accessible.onPressAction: clicked()
                Keys.onReturnPressed: clicked()
                Keys.onEnterPressed: clicked()
                Keys.onSpacePressed: clicked()
                readonly property bool visualFocus: activeFocus
                FocusRing { parent: option; target: option }
                opacity: root.said === "" || root.said === String(index) ? 1 : 0.4
                onClicked: if (interactive) root.answer(String(index))
            }
        }
    }

    Grid {
        id: shots
        width: parent.width
        columns: Math.min(2, (root.of.pictures ?? []).length)
        spacing: Theme.space3
        visible: root.of.kind === "look"
        Repeater {
            model: root.of.pictures ?? []
            Column {
                id: shot
                required property var modelData
                width: (shots.width - (shots.columns - 1) * Theme.space3) / shots.columns
                spacing: Theme.space2
                Image { width: parent.width; height: width * 9 / 16; sourceSize.width: 1280; asynchronous: true; fillMode: Image.PreserveAspectFit; source: "file://" + shot.modelData.path.split("/").map(encodeURIComponent).join("/")
                    Label { visible: parent.status === Image.Error; anchors.centerIn: parent; text: "This picture cannot be shown"; color: Theme.textMuted }
                }
                Label { text: shot.modelData.title; textStyle: "caption"; color: Theme.textMuted }
            }
        }
    }

    // A key goes from here into the keyring and nowhere else
    TextField { id: key; visible: root.of.kind === "key" && root.said === ""; width: Math.min(460, parent.width); label: "The key"; field.echoMode: TextInput.Password; field.enabled: !root.sent }
    TextField { id: why; visible: root.wrong && root.said === ""; width: Math.min(560, parent.width); label: root.of.kind === "look" ? "What is wrong?" : "Why not?"; placeholderText: "A word is enough" }

    Notice { width: parent.width; visible: root.error !== ""; kind: "error"; word: "Not done"; text: root.error }
    Notice {
        width: parent.width
        visible: root.said !== ""
        readonly property bool no: root.said === "no" || root.said === "wrong"
        kind: no ? "info" : "done"
        word: root.of.kind === "yes" ? no ? "You said no" : "You said yes" : root.of.kind === "key" && !no ? "Kept" : "Answered"
        text: (root.card?.answer ? Words.when(root.card.answer.at, WorkshopStore.now) : "") + (root.card?.answer?.why ? ": " + root.card.answer.why : "")
    }

    Row {
        visible: root.said === "" && root.of.kind !== "question"
        spacing: Theme.space2
        readonly property bool look: root.of.kind === "look"
        Button { visible: !root.wrong && root.of.kind !== "key"; enabled: !root.sent; text: parent.look ? "It is good" : root.sent && root.of.sealed ? "Waits for the password" : "Yes"; variant: "primary"; onClicked: root.answer(parent.look ? "good" : "yes") }
        Button { visible: !root.wrong && root.of.kind === "key"; enabled: !root.sent && key.field.text !== ""; text: "Keep it"; variant: "primary"; onClicked: root.keep() }
        Button { visible: !root.wrong; enabled: !root.sent; text: parent.look ? "Something is wrong" : root.of.kind === "key" ? "Not now" : "No"; onClicked: { root.wrong = true; why.field.forceActiveFocus() } }
        Button { visible: root.wrong; enabled: !root.sent; text: "Send it"; variant: "primary"; onClicked: root.answer(parent.look ? "wrong" : "no") }
        Button { visible: root.wrong; text: "Back"; variant: "quiet"; onClicked: root.wrong = false }
        Label { visible: !root.wrong && root.of.sealed === true && !root.sent; anchors.verticalCenter: parent.verticalCenter; leftPadding: Theme.space2; text: "Yes asks for your password"; textStyle: "caption"; color: Theme.textMuted }
        Button { visible: !root.wrong && WorkshopStore.wanted?.id === root.id; text: "See the run"; iconName: "list-checks"; variant: "quiet"; onClicked: WorkshopStore.page = "tests" }
    }
}

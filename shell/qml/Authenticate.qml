// The password an app needs for more rights (polkit): changing the machine's theme, mounting a
// drive of another user, Settings writing for the machine. Quickshell is the polkit agent of the
// session; this is its window, in the middle over a scrim, with the keyboard to itself until it is
// answered. Enter allows, Esc cancels. A wrong password shakes the field, sounds as on the lock
// screen and asks again; several requests are answered one after the other. The owl beside the
// question wakes, for something needs an answer, and its beak turns red at a wrong one.
import QtQuick
import Quickshell
import Quickshell.Services.Polkit
import Quickshell.Wayland
import Strix

Scope {
    id: root

    readonly property var flow: agent.flow
    property string error: ""

    PolkitAgent {
        id: agent
        onAuthenticationRequestStarted: {
            root.error = ""
            field.text = ""
        }
    }

    Connections {
        target: root.flow
        ignoreUnknownSignals: true
        function onAuthenticationFailed() {
            root.error = "Wrong password"
            field.text = ""
            field.shake()
            Sounds.play("error")
        }
    }

    /// What an app asks for, in words: systemd names only the unit it is to start
    function asked(message) {
        const unit = /'strix-([a-z-]+)(?:@([^']*))?\.service'/.exec(message)
        if (!unit) return message
        const of = (unit[2] || "").replace(/\\x([0-9a-f]{2})/g, (all, code) => String.fromCharCode(parseInt(code, 16)))
        return unit[1] === "update" ? "To update Strix"
            : unit[1] === "generation" ? "To go to version " + of
            : unit[1] === "store-install" ? "To install " + of
            : unit[1] === "store-remove" ? "To remove " + of : message
    }

    function allow() {
        if (!root.flow || !root.flow.isResponseRequired) return
        root.error = ""
        root.flow.submit(field.text)
        field.text = ""
    }

    function cancel() {
        if (root.flow) root.flow.cancelAuthenticationRequest()
    }

    Presence { id: presence; open: agent.isActive }

    PanelWindow {
        visible: presence.present
        WlrLayershell.namespace: "strix-authenticate"
        WlrLayershell.layer: WlrLayer.Overlay
        // A password goes nowhere else while it is asked for
        WlrLayershell.keyboardFocus: agent.isActive ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: Theme.alpha(Theme.scrim, Theme.scrim.a * presence.shown)

        // It has the keyboard to itself, so it needs no grab; a click beside it is no answer
        WayOut {
            name: "authenticate"
            names: []
            open: agent.isActive
            first: field.field
            stays: true
            onDismissed: root.cancel()
        }

        Surface {
            id: ask
            // The question is cut in from its middle, like an engraving; what stands on it follows the pointer
            stage: true
            Connections {
                target: presence
                function onOpenChanged() { if (presence.open) ask.engraveFrom(0.5, 0.5) }
            }
            elevation: "panel"
            opacity: presence.shown
            scale: 0.98 + 0.02 * presence.shown
            width: 380
            height: body.implicitHeight + 2 * Theme.space5
            anchors.centerIn: parent

            Column {
                id: body
                x: Theme.space5
                y: Theme.space5
                width: parent.width - 2 * Theme.space5
                spacing: Theme.space2

                Row {
                    spacing: Theme.space3
                    Item {
                        width: 120
                        height: 70
                        // There only while the question is
                        Loader {
                            active: presence.present
                            sourceComponent: Owl {
                                id: owl
                                width: 120
                                mood: "asleep"
                                typing: field.text !== ""
                                bad: root.error !== ""
                                Timer { interval: 320; running: true; onTriggered: owl.mood = "awake" }
                            }
                        }
                    }
                    Label { anchors.verticalCenter: parent.verticalCenter; textStyle: "title"; color: Theme.text; text: "Password needed" }
                }

                Label {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    color: Theme.textMuted
                    lineHeightMode: Text.ProportionalHeight
                    lineHeight: 1.4
                    text: root.flow ? root.asked(root.flow.message) : ""
                }

                Label {
                    width: parent.width
                    visible: text !== ""
                    textStyle: "caption"
                    color: Theme.textFaint
                    text: root.flow && root.flow.selectedIdentity ? "As " + root.flow.selectedIdentity.displayName : ""
                }

                Item { width: 1; height: Theme.space2 }

                TextField {
                    id: field
                    width: parent.width
                    // The round groove of a SearchField, with its line of light
                    ground: "FieldSoft.qml"
                    size: Theme.control + Theme.space2
                    placeholderText: root.flow && root.flow.inputPrompt !== "" ? root.flow.inputPrompt.replace(/:\s*$/, "") : "Password"
                    echoMode: root.flow && root.flow.responseVisible ? TextInput.Normal : TextInput.Password
                    enabled: root.flow ? root.flow.isResponseRequired : false
                    error: root.error !== "" ? root.error
                        : root.flow && root.flow.supplementaryIsError ? root.flow.supplementaryMessage : ""
                    help: root.flow && !root.flow.supplementaryIsError ? root.flow.supplementaryMessage : ""
                    onAccepted: root.allow()
                    // The password is being looked at
                    WaitCells { visible: agent.isActive && !!root.flow && !root.flow.isResponseRequired; running: visible; width: Theme.icon }
                }

                Row {
                    anchors.right: parent.right
                    spacing: Theme.space2
                    // Clear of the light under the field
                    topPadding: Theme.space1
                    Button { text: "Cancel"; variant: "quiet"; onClicked: root.cancel() }
                    Button {
                        text: "Allow"
                        variant: "primary"
                        enabled: root.flow ? root.flow.isResponseRequired : false
                        onClicked: root.allow()
                    }
                }
            }
        }
    }
}

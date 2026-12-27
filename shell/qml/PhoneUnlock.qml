// Settings › Phone, unlocking: the owner's finger on the phone opens the lock screen (packages/unlock).
// Set up in three steps: the phone makes a key, both ends show the same six digits, and the password
// window hands the key to the service that checks it. Taking it away needs no password.
import QtQuick
import Quickshell.Io
import Strix

SettingsGroup {
    id: root

    /// What the service says (PhoneLink.status.unlock): null where there is none
    readonly property var stands: PhoneLink.status.unlock || null
    readonly property bool on: root.stands?.on === true
    /// The phone it could be: one that can do it now, else the first
    readonly property var phone: PhoneLink.devices.find(d => d.unlock) || PhoneLink.phone || PhoneLink.devices[0] || null
    /// "" · "phone" (it makes its key) · "compare" (six digits at both ends) · "password"
    property string step: ""
    /// What the phone made: { code, phone }
    property var made: null
    property string problem: ""

    title: "Unlock"

    function when(seconds) {
        const at = new Date(seconds * 1000), now = new Date()
        const day = at.toDateString() === now.toDateString() ? "today" : Qt.formatDate(at, "d MMMM")
        return { day: day, time: Qt.formatTime(at, "HH:mm") }
    }

    function begin() {
        root.problem = ""
        root.step = "phone"
        PhoneLink.call("unlock.enrol", { fingerprint: root.phone.fingerprint }, made => {
            // Given up meanwhile
            if (root.step !== "phone") return
            root.made = made
            root.step = "compare"
        })
    }

    function giveUp() {
        if (root.step === "") return
        root.step = ""
        root.made = null
        PhoneLink.call("unlock.cancel", {})
    }

    function accept() {
        root.step = "password"
        enrol.stdinEnabled = true
        enrol.running = true
    }

    function withdraw() {
        root.problem = ""
        PhoneLink.call("unlock.withdraw", {})
    }

    // The service of root takes the key: the password window of the shell asks first
    Process {
        id: enrol
        command: ["/run/wrappers/bin/pkexec", "/run/current-system/sw/bin/strix-unlock", "enrol"]
        stderr: StdioCollector { id: said }
        onStarted: {
            write(JSON.stringify(root.made.phone))
            stdinEnabled = false
        }
        onExited: code => {
            if (code === 0) {
                root.step = ""
                root.made = null
                PhoneLink.refresh()
                return
            }
            root.problem = code === 126 || code === 127 ? "Not set up: the password was not given."
                : said.text.trim() || "Not set up."
            root.giveUp()
        }
    }

    Connections {
        target: PhoneLink
        function onProblem(method, message) {
            if (method === "unlock.withdraw") root.problem = message
            if (method !== "unlock.enrol" || root.step !== "phone") return
            root.problem = message
            root.step = ""
        }
    }

    SettingsRow {
        row: "unlock"
        title: root.on ? "Unlock with " + root.stands.name : "Unlock with this phone"
        text: root.problem !== "" ? root.problem
            : root.step === "phone" ? "The phone asks whether it may. Say yes there."
            // Why it would not work right now, such as a phone that comes in over Tailscale
            : root.on ? root.stands.why || "Press Enter at the lock screen, then touch the phone. Only at home."
            : root.step === "" && root.phone && !root.phone.unlock ? root.phone.unlock_why
            : "Your fingerprint on the phone opens the lock screen. Only at home. The password still works."
        problem: root.problem !== ""
        value: {
            if (!root.on || root.step !== "") return ""
            if (root.stands.closed) return "After your password"
            const last = root.stands.last, at = root.when(last || root.stands.since)
            return last ? "Last used " + at.day + " at " + at.time : "On since " + at.day
        }
        WaitCells {
            visible: root.step === "phone" || root.step === "password"
            running: visible
            width: Theme.icon
            height: width
            anchors.verticalCenter: parent.verticalCenter
        }
        Button {
            visible: root.step === "" && !root.on
            text: "Set up"
            enabled: PhoneLink.running && !!root.phone && root.phone.unlock
            onClicked: root.begin()
        }
        Button { visible: root.step === "phone"; variant: "quiet"; text: "Cancel"; onClicked: root.giveUp() }
        Button { visible: root.step === "" && root.on; text: "Withdraw"; onClicked: root.withdraw() }
    }

    // The same six digits at both ends: no other key came in between
    Item {
        visible: root.step === "compare" || root.step === "password"
        width: parent.width
        height: visible ? digits.height + 2 * Theme.space5 : 0
        Column {
            id: digits
            anchors.centerIn: parent
            width: parent.width
            spacing: Theme.space3
            Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; textStyle: "label"; text: "Does the phone show the same?" }
            Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; textStyle: "title"; text: root.made ? root.made.code : "" }
            Label {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                textStyle: "caption"
                color: Theme.textMuted
                text: "After a yes this desktop asks for your password once."
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.space2
                Button { text: "No"; variant: "quiet"; enabled: root.step === "compare"; onClicked: root.giveUp() }
                Button { text: "Yes, the same"; enabled: root.step === "compare"; onClicked: root.accept() }
            }
        }
    }
}

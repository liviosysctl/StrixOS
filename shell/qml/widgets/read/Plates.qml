// The line to the theme service of the session: whether the plate changes by itself, and the calls
// that change it now. Open only while a widget needs it.
pragma Singleton
import QtQuick
import Strix.Shell

Reader {
    id: root

    /// The state of the service, or null without it
    property var said: null
    readonly property bool kept: !!said && said.keep === true

    function call(method, params) { if (loader.item) loader.item.call(method, params || {}, s => { if (s) root.said = s }) }

    Loader {
        id: loader
        active: root.on
        sourceComponent: Backend {
            service: "theme"
            retry: 15000
            onConnectedChanged: if (connected) call("state", {}, s => root.said = s); else root.said = null
            Component.onCompleted: if (connected) call("state", {}, s => root.said = s)
            onEvent: (name, data) => { if (name === "changed") root.said = data }
        }
    }
}

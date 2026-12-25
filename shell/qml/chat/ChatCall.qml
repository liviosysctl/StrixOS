// The questions of one view to the assistant. An answer that comes after the view has gone is let go;
// what has to happen all the same is asked over the link itself.
//   ChatCall { id: line; store: root.app.store }
//   line.ask("memory", { id: who }, entries => …, why => …)
import QtQuick

QtObject {
    id: root

    required property var store

    function ask(method, params, done, refused) {
        root.store.link.ask(method, params, r => { if (root && done) done(r) }, why => { if (root && refused) refused(why) })
    }
}

// The dialog that chooses files: the one of the desktop where there is one, else the one of Qt.
// Loaded only when it is first asked for.
import QtQuick.Dialogs
import Quickshell

FileDialog {
    signal chosen(var urls)
    title: "Add files"
    fileMode: FileDialog.OpenFiles
    currentFolder: "file://" + Quickshell.env("HOME")
    onAccepted: chosen(selectedFiles)
}

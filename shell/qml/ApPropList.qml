pragma Singleton
// What props.json says of the props Livio supplied (ApertureAssets/import.sh props): read once
// for every prop of the building (ApPropModel3D, ApPortalScene3D), not by each of them.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: list

    /// The folder of the props, ending in a slash, as a file:// URL: the last one asked for
    property string dir: ""
    FileView { id: file; path: list.dir === "" ? "" : list.dir.replace(/^file:\/\//, "") + "props.json"; blockLoading: true; printErrors: false }
    readonly property var all: { try { return JSON.parse(file.text()) } catch (e) { return [] } }
    /// The entry of a prop, or null
    function entry(name) { return all.find(p => p.name === name) || null }
}

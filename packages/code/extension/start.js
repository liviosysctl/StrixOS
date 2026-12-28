// Runs before every start of the editor (default.nix), with the Node of the editor itself:
//   node start.js USER_DATA SETTINGS SHARED ARGV
// SETTINGS and ARGV: what settings.json and argv.json begin with.
// Makes the theme, and hands over what the editor would only know from its second start on.
"use strict";
const fs = require("fs"), path = require("path"), os = require("os");
const theme = require("./theme.js");
const [data, settings, shared, argv] = process.argv.slice(2);
const user = path.join(data, "User"), state = path.join(user, "globalStorage");
fs.mkdirSync(state, { recursive: true });

/** One part that fails (no theme session, a full disk) must not keep the others from their turn */
const part = (name, work) => { try { work(); } catch (e) { console.error(`${name}: ${e.message}`); } };

part("theme", () => { const tokens = theme.tokensFile(); if (tokens) theme.write(tokens, process.env.STRIX_CODE_THEME, theme.options()); });

// The defaults of an extension are taken from this file while the window is built, and the extension is read later
part("defaults", () => {
    const file = path.join(data, "CachedConfigurations/defaults/__default__profile__-configurationDefaultsOverrides/configuration.json");
    const text = JSON.stringify(require("./package.json").contributes.configurationDefaults);
    if (fs.existsSync(file) && fs.readFileSync(file, "utf8") === text) return;
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, text);
});

part("settings", () => {
    for (const [file, seed] of [[path.join(user, "settings.json"), settings], [path.join(shared, "argv.json"), argv]]) if (!fs.existsSync(file)) fs.writeFileSync(file, fs.readFileSync(seed));
});

/** The folders whose code may run its tools: those the person made in the home, and the machine. What came from
 *  elsewhere (Downloads, a stick) and a folder made later ask once, when they are opened. */
function trusted() {
    const home = os.homedir(), more = (process.env.STRIX_CODE_TRUST || "").split(":").filter(Boolean);
    let downloads = path.join(home, "Downloads");
    try {
        const named = /^XDG_DOWNLOAD_DIR="(.*)"$/m.exec(fs.readFileSync(path.join(process.env.XDG_CONFIG_HOME || path.join(home, ".config"), "user-dirs.dirs"), "utf8"));
        if (named) downloads = path.resolve(named[1].replace("$HOME", home));
    } catch { /* the usual name */ }
    const own = fs.readdirSync(home, { withFileTypes: true }).filter(e => e.isDirectory() && !e.name.startsWith(".")).map(e => path.join(home, e.name)).filter(f => f !== downloads);
    return [...own, "/etc/nixos", ...more];
}

// What no setting can say, only before the very first start. The side bar begins with the files alone: Outline and
// Timeline come back with a right click on its head.
part("state", () => {
    const store = path.join(state, "state.vscdb");
    if (fs.existsSync(store)) return;
    const { DatabaseSync } = require("node:sqlite");
    const db = new DatabaseSync(store);
    db.exec("CREATE TABLE IF NOT EXISTS ItemTable (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB)");
    const put = db.prepare("INSERT INTO ItemTable (key, value) VALUES (?, ?)");
    put.run("workbench.explorer.views.state.hidden", JSON.stringify(["outline", "timeline"].map(id => ({ id, isHidden: true }))));
    // Wide enough for the names at the size Strix writes in
    put.run("workbench.sideBar.size", "340");
    put.run("content.trust.model.key", JSON.stringify({ uriTrustInfo: trusted().map(folder => ({ uri: { $mid: 1, path: folder, scheme: "file" }, trusted: true })) }));
    db.close();
});

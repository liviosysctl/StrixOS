// Runs before every start of the editor (package.nix), with the Node of the editor itself:
//   node start.js USER_DATA SEED
// Makes the theme, and hands over what the editor would only know from its second start on.
"use strict";
const fs = require("fs"), path = require("path");
const theme = require("./theme.js");
const [data, seed] = process.argv.slice(2);
const user = path.join(data, "User"), state = path.join(user, "globalStorage");
fs.mkdirSync(state, { recursive: true });

theme.write(theme.tokensFile(), process.env.STRIX_CODE_THEME, theme.options());

// The defaults of an extension are taken from this file while the window is built, and the extension is read later
const cache = path.join(data, "CachedConfigurations/defaults/__default__profile__-configurationDefaultsOverrides");
fs.mkdirSync(cache, { recursive: true });
fs.writeFileSync(path.join(cache, "configuration.json"), JSON.stringify(require("./package.json").contributes.configurationDefaults));

const settings = path.join(user, "settings.json");
if (!fs.existsSync(settings)) fs.writeFileSync(settings, fs.readFileSync(seed));

// What no setting can say, only before the very first start. The side bar begins with the files alone: Outline and
// Timeline come back with a right click on its head. The folders of the person's own work are trusted, others ask.
const store = path.join(state, "state.vscdb");
if (!fs.existsSync(store)) {
    const { DatabaseSync } = require("node:sqlite");
    const db = new DatabaseSync(store);
    db.exec("CREATE TABLE IF NOT EXISTS ItemTable (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB)");
    const put = db.prepare("INSERT INTO ItemTable (key, value) VALUES (?, ?)");
    const trusted = (process.env.STRIX_CODE_TRUST || "").split(":").filter(Boolean);
    put.run("workbench.explorer.views.state.hidden", JSON.stringify(["outline", "timeline"].map(id => ({ id, isHidden: true }))));
    // Wide enough for the names at the size Strix writes in
    put.run("workbench.sideBar.size", "340");
    put.run("content.trust.model.key", JSON.stringify({ uriTrustInfo: trusted.map(folder => ({ uri: { $mid: 1, path: folder, scheme: "file" }, trusted: true })) }));
    db.close();
}

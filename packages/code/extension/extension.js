// Follows the plate of the desktop: when the theme engine writes tokens.json, the theme of the editor is written anew,
// and the editor, which watches it, changes its colours. Only between a dark and a light plate a setting has to change.
"use strict";
const vscode = require("vscode");
const fs = require("fs");
const path = require("path");
const theme = require("./theme.js");

const names = { dark: "Strix", light: "Strix Light" };

function activate(context) {
    const out = process.env.STRIX_CODE_THEME, tokens = theme.tokensFile();
    if (!out || !tokens) return;
    let wait;
    const follow = () => {
        let light;
        // Half written: the next event brings the rest
        try { light = theme.write(tokens, out, theme.options()); } catch { return; }
        const look = vscode.workspace.getConfiguration("workbench"), now = look.get("colorTheme"), want = light ? names.light : names.dark;
        // Somebody who chose another theme keeps it
        if (now !== want && Object.values(names).includes(now)) look.update("colorTheme", want, vscode.ConfigurationTarget.Global);
    };
    // The folder, not the file: the engine puts a new file in its place
    const watcher = fs.watch(path.dirname(tokens), (_, name) => { if (name && name !== "tokens.json") return; clearTimeout(wait); wait = setTimeout(follow, 60); });
    context.subscriptions.push({ dispose() { clearTimeout(wait); watcher.close(); } });
    follow();
}
module.exports = { activate, deactivate() {} };

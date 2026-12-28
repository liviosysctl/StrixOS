// Writes the defaults and the names of the colours into the manifest of the extension, at build time.
"use strict";
const fs = require("fs"), path = require("path");
const [defaults, folder] = process.argv.slice(2);
const { colours, above, usual } = require("./theme.js");
const at = path.join(folder, "package.json"), manifest = JSON.parse(fs.readFileSync(at, "utf8"));
manifest.contributes.configurationDefaults = JSON.parse(fs.readFileSync(defaults, "utf8"));
const named = (id, description, colour) => ({ id, description, defaults: { dark: colour, light: colour, highContrast: colour, highContrastLight: colour } });
manifest.contributes.colors = [
    ...colours().map(id => named(id, "Strix: " + id.slice(6), "foreground")),
    ...above.map(n => named("strix.terminal" + n, "Strix: colour " + n + " of the terminal", usual(n))),
];
fs.writeFileSync(at, JSON.stringify(manifest, null, 2));

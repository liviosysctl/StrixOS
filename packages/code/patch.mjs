// Puts the Strix look into an unpacked VSCodium. Every change states what it expects to find: when a new version of
// VSCodium has moved it, the build stops here with the name of the place, instead of an editor that looks wrong.
//   node patch.mjs RESOURCES_APP WORKBENCH_FOLDER NAME COMMAND
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";

const [app, own, name, command] = process.argv.slice(2);
const out = path.join(app, "out");
const changed = new Set();

/** Replaces exactly `times` places that match, or stops */
function change(file, name, pattern, value, times = 1) {
    const at = path.join(out, file), text = fs.readFileSync(at, "utf8");
    const found = [...text.matchAll(new RegExp(pattern, pattern.flags.includes("g") ? pattern.flags : pattern.flags + "g"))].length;
    if (found !== times) throw new Error(`patch.mjs: "${name}" is there ${found} times in ${file} and not ${times}: VSCodium has changed, look at it anew`);
    fs.writeFileSync(at, text.replace(pattern, value));
    changed.add(file);
    console.log("patched:", name);
}

fs.cpSync(own, path.join(out, "strix"), { recursive: true });

// The style sheet comes after the one of the workbench, so it wins where both are equally exact
change("vs/code/electron-browser/workbench/workbench.html", "style sheet", /(<link rel="stylesheet" href="[^"]*workbench\.desktop\.main\.css">)/, `$1\n\t\t<link rel="stylesheet" href="../../../../strix/strix.css">`);
// The script comes before the workbench: it says one thing the workbench asks for while it starts
change("vs/code/electron-browser/workbench/workbench.html", "script", /(<script src="\.\/workbench\.js" type="module"><\/script>)/, `<script src="../../../../strix/strix.js" type="module"></script>\n\t$1`);

// Themes may lie outside of their extension, in a folder named by the environment: the store is read only, and the
// colours change while the editor runs. `_watch` of a theme does the rest, it is part of VS Code
change("vs/workbench/workbench.desktop.main.js", "place of a theme", /let (\w+)=(\w+)\((\w+),(\w+)\.path\);(?=\w+\(\1,\3\)\|\|\w+\?\.warn\([^;]*themesExtPoint\.name)/,
    (_, at, join, folder, theme) => `let ${at}=${theme}.path[0]==="$"?${folder}.with({path:${theme}.path.replace(/^\\$(\\w+)/,(m,n)=>globalThis.vscode.process.env[n]??"/")}):${join}(${folder},${theme}.path);`);

// The rows of the command palette have the height of the other rows of Strix, and it is wide enough for a whole command.
// Both are numbers in the script: the list reckons with them, so a style sheet cannot change them
change("vs/workbench/workbench.desktop.main.js", "rows of the palette", /(getHeight\((\w+)\)\{return \2 instanceof \w+\?)30:(\2\.saneDetail\?)44:22\}/, (_, head, item, detail) => `${head}34:${detail}58:34}`);
change("vs/workbench/workbench.desktop.main.js", "width of the palette", /static\{this\.MAX_WIDTH=600\}/, "static{this.MAX_WIDTH=760}");

// The theme of the desktop sets more than sixteen colours of the terminal, and the prompt paints with them. The editor
// only knows sixteen, its terminal (xterm.js) all of them
change("vs/workbench/workbench.desktop.main.js", "colours of the terminal", /(brightWhite:(\w+)\.getColor\(\w+\[15\]\)\?\.toString\(\))\}/, '$1,extendedAnsi:Array.from({length:240},(_,i)=>$2.getColor("strix.terminal"+(i+16))?.toString())}');

// Pages of extensions (the panel of Claude, previews) are told the font and the size of the rest: the "sans-serif" of
// Electron is Arial, whatever the system says
change("vs/workbench/workbench.desktop.main.js", "font of the pages", /\{"vscode-font-family":\w+,"vscode-font-weight":"normal","vscode-font-size":"13px",/, `{"vscode-font-family":'"Barlow", sans-serif',"vscode-chat-font-family":'"Barlow", sans-serif',"vscode-chat-font-size":"16px","vscode-font-weight":"normal","vscode-font-size":"15px",`);

// At the first start Electron fetched a dictionary from Google, for a spelling check that no window of the editor uses.
// Switching the check off does not stop that, only a session without languages does
change("main.js", "dictionary from the net", /^/, 'import{app as strixApp}from"electron";strixApp.on("session-created",s=>s.setSpellCheckerLanguages([]));\n');

// The first page of the settings begins with what one looks for, and the chat of the editor is off
change("vs/workbench/workbench.desktop.main.js", "settings used most", /("editor\.fontFamily","editor\.wordWrap",)"chat\.agent\.maxRequests",/g, "$1", 2);
change("vs/workbench/workbench.desktop.main.js", "settings of the chat", /\{id:"chat",label:\w+\(\d+,null\),children:\[(?:\{id:"chat\/\w+",label:\w+\(\d+,null\),settings:\[[^\]]*\]\},?)+\]\},/, "");

// Its own checks (the notice "Your installation appears to be corrupt") get the sums of the changed files
const productFile = path.join(app, "product.json"), product = JSON.parse(fs.readFileSync(productFile, "utf8"));
const sum = file => crypto.createHash("sha256").update(fs.readFileSync(path.join(out, file))).digest("base64").replace(/=+$/, "");
for (const file of changed) {
    if (!file.startsWith("vs/")) continue; // the main process is not on its list
    if (!(file in product.checksums)) throw new Error(`patch.mjs: product.json no longer lists ${file}`);
    product.checksums[file] = sum(file);
}
for (const [file, value] of Object.entries(product.checksums)) if (sum(file) !== value) throw new Error(`patch.mjs: the sum of ${file} is made in another way now`);
// The first start shows the start page like every other one, not the guide through VSCodium
product.openToWelcomeMainPage = true;
// argv.json and what it keeps for all its windows lie with the data of the person, not in a folder of the home
Object.assign(product, { dataFolderName: `.local/share/${command}`, nameShort: name, nameLong: name, linuxDesktopName: command, linuxIconName: command });
fs.writeFileSync(productFile, JSON.stringify(product, null, 2));

// The name of its windows for the compositor, which finds sign and name by the entry
const packageFile = path.join(app, "package.json"), manifest = JSON.parse(fs.readFileSync(packageFile, "utf8"));
if (manifest.desktopName !== "codium.desktop") throw new Error("patch.mjs: package.json names the entry in another way now");
fs.writeFileSync(packageFile, JSON.stringify({ ...manifest, desktopName: `${command}.desktop` }, null, 2));

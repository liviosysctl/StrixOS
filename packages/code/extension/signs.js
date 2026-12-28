// A sign before every file, as in the terminal: the glyphs of the Nerd Font, each in a colour of its palette.
"use strict";
const path = require("path");

// Sign and number of the colour in the terminal's palette. 8: it steps back
const kinds = {
    file: ["f0f6", 8], text: ["f15c", 7], folder: ["ea83", 8], open: ["eaf7", 8], code: ["f121", 3], gear: ["e615", 8], lock: ["f023", 8], git: ["f1d3", 9],
    nix: ["f313", 4], rust: ["e7a8", 9], qml: ["f375", 2], kotlin: ["e634", 5], markdown: ["f48a", 6], shell: ["f489", 2], toml: ["e6b2", 11], json: ["e60b", 3], yaml: ["e6a8", 13],
    js: ["e60c", 3], ts: ["e628", 4], css: ["e749", 12], html: ["f13b", 9], python: ["e606", 4], lua: ["e620", 12], c: ["e61e", 4], cpp: ["e61d", 4], tf: ["e69a", 13], sql: ["f1c0", 6], xml: ["f05c0", 11], svg: ["f0721", 11],
    picture: ["f1c5", 13], film: ["f03d", 13], sound: ["f001", 6], font: ["f031", 7], pdf: ["f1c1", 9], packed: ["f410", 8], key: ["eb11", 10], diff: ["f440", 2], shader: ["f0e7", 11], docker: ["e650", 4], licence: ["e60a", 7], book: ["f02d", 6], make: ["e673", 8], app: ["f2d0", 12], log: ["f18d", 8],
};
const endings = {
    nix: ["nix"], rust: ["rs"], qml: ["qml", "qmldir", "qrc"], kotlin: ["kt", "kts", "gradle"], markdown: ["md", "mdx"], shell: ["sh", "zsh", "bash", "fish"], toml: ["toml"], json: ["json", "jsonc", "json5"], yaml: ["yaml", "yml"],
    js: ["js", "mjs", "cjs", "jsx"], ts: ["ts", "tsx", "mts"], css: ["css", "scss", "less"], html: ["html", "htm"], python: ["py"], lua: ["lua"], c: ["c", "h"], cpp: ["cpp", "cc", "hpp"], tf: ["tf", "hcl", "tfvars", "tfstate"], sql: ["sql"], xml: ["xml", "plist", "tmtheme"], svg: ["svg"],
    picture: ["png", "jpg", "jpeg", "webp", "avif", "gif", "ico", "icns", "bmp"], film: ["mp4", "webm", "mkv", "mov"], sound: ["mp3", "ogg", "opus", "wav", "flac", "m4a"], font: ["ttf", "otf", "woff", "woff2"], pdf: ["pdf"], packed: ["zip", "gz", "xz", "zst", "tar", "vsix", "apk", "iso"],
    key: ["pem", "key", "pub", "age", "crt"], diff: ["diff", "patch"], shader: ["frag", "vert", "glsl", "qsb", "wgsl"], text: ["txt", "csv"], gear: ["conf", "ini", "cfg", "env", "properties", "rules", "service", "policy", "sieve"], app: ["desktop"], lock: ["lock"], log: ["log"],
};
const names = {
    lock: ["flake.lock", "cargo.lock", "package-lock.json"], git: [".gitignore", ".gitattributes", ".gitmodules", ".git-blame-ignore-revs", ".gitkeep"], licence: ["license", "licence", "license.txt", "license.md"], book: ["readme.md", "readme"], make: ["makefile", "justfile", "cmakelists.txt"],
    docker: ["dockerfile", "docker-compose.yml", "containerfile"], gear: [".editorconfig", ".envrc", ".env", "treefmt.nix"], log: ["changelog.md"],
};

/** The file sign theme of the editor. `font`: a Nerd Font on the disk */
function fileSigns(p, font) {
    const own = Object.fromEntries(Object.entries(kinds).map(([name, [glyph, n]]) => [name, { fontCharacter: "\\" + glyph, fontColor: n === 8 ? p.muted : p.ansi(n) }]));
    const all = (table, extra = {}) => Object.assign(Object.fromEntries(Object.entries(table).flatMap(([kind, list]) => list.map(e => [e, kind]))), extra);
    return {
        // The path is taken from the place of this file
        fonts: [{ id: "strix-signs", src: [{ path: path.relative(process.env.STRIX_CODE_THEME || "/", font || "/dev/null"), format: "truetype" }], weight: "normal", style: "normal", size: "112%" }],
        iconDefinitions: own, file: "file", folder: "folder", folderExpanded: "open", rootFolder: "folder", rootFolderExpanded: "open",
        fileExtensions: all(endings), fileNames: all(names),
        languageIds: { shellscript: "shell", rust: "rust", nix: "nix", qml: "qml", kotlin: "kotlin", markdown: "markdown", python: "python", javascript: "js", typescript: "ts", json: "json", jsonc: "json", yaml: "yaml", toml: "toml", dockerfile: "docker", ignore: "git", properties: "gear", log: "log", sql: "sql", css: "css", html: "html", lua: "lua", opentofu: "tf", terraform: "tf" },
    };
}
module.exports = { fileSigns };

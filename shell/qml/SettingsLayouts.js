// The keyboard layouts people ask for, by the names of xkb. Any other xkb name can be typed as well.
.pragma library

const names = {
    al: "Albanian", ara: "Arabic", am: "Armenian", az: "Azerbaijani", by: "Belarusian", be: "Belgian",
    bd: "Bangla", ba: "Bosnian", br: "Portuguese (Brazil)", bg: "Bulgarian", ca: "French (Canada)",
    cn: "Chinese", hr: "Croatian", cz: "Czech", dk: "Danish", nl: "Dutch", gb: "English (UK)",
    us: "English (US)", au: "English (Australia)", ee: "Estonian", fo: "Faroese", fi: "Finnish",
    fr: "French", ge: "Georgian", de: "German", at: "German (Austria)", ch: "German (Switzerland)",
    gr: "Greek", il: "Hebrew", hu: "Hungarian", is: "Icelandic", in: "Indian", id: "Indonesian",
    ir: "Persian", ie: "Irish", it: "Italian", jp: "Japanese", kz: "Kazakh", kr: "Korean",
    kg: "Kyrgyz", latam: "Spanish (Latin America)", lv: "Latvian", lt: "Lithuanian", mk: "Macedonian",
    mt: "Maltese", me: "Montenegrin", mn: "Mongolian", np: "Nepali", no: "Norwegian", pk: "Urdu",
    pl: "Polish", pt: "Portuguese", ro: "Romanian", ru: "Russian", rs: "Serbian", sk: "Slovak",
    si: "Slovenian", es: "Spanish", se: "Swedish", th: "Thai", tr: "Turkish", ua: "Ukrainian",
    uz: "Uzbek", vn: "Vietnamese", za: "English (South Africa)",
    // A layout with its variant, as xkb writes them
    "ch(fr)": "French (Switzerland)", "us(intl)": "English (US, international)", "de(nodeadkeys)": "German (no dead keys)"
}

function name(code) {
    const m = /^(.+)\((.+)\)$/.exec(code)
    return names[code] || (m ? (names[m[1]] || m[1]) + ", " + m[2] : code)
}
/// "ch,us" and "fr," of Hyprland as ["ch(fr)", "us"], and back
function join(layouts, variants) {
    const v = variants.split(",")
    return layouts.split(",").filter(l => l !== "").map((l, i) => (v[i] || "") !== "" ? l + "(" + v[i] + ")" : l)
}
function layoutsOf(codes) { return codes.map(c => c.replace(/\(.*$/, "")).join(",") }
function variantsOf(codes) { return codes.map(c => (/\((.*)\)$/.exec(c) || ["", ""])[1]).join(",") }

/// The layouts a search finds, without those in `taken`. Only where none is known by it, the text is
/// offered as a name of xkb: half a word taken for one would leave a keyboard that types nothing
function find(text, taken) {
    const t = text.toLowerCase()
    if (t === "") return []
    const all = Object.keys(names).filter(c => taken.indexOf(c) < 0)
    const hits = all.filter(c => c === t || names[c].toLowerCase().indexOf(t) >= 0)
        .sort((a, b) => (b === t) - (a === t) || names[a].toLowerCase().indexOf(t) - names[b].toLowerCase().indexOf(t) || names[a].localeCompare(names[b]))
        .slice(0, 6).map(c => ({ text: names[c], detail: c, value: c }))
    if (hits.length === 0 && /^[a-z]{2,8}(\([a-z0-9_-]+\))?$/.test(t) && !names[t] && taken.indexOf(t) < 0) hits.push({ text: "The xkb layout “" + t + "”", detail: t, value: t })
    return hits
}

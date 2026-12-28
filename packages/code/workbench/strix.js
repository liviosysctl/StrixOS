// What a style sheet cannot know: which picture is on the desktop, and where its light stands at this hour. Both end
// up as variables for strix.css. Nothing here touches the parts of the editor.
// The defaults lie ready in the cache of the editor (extension/start.js). It reads them only when this is set
localStorage.setItem("DefaultOverridesCacheExists", "yes");

const root = document.documentElement;
const env = globalThis.vscode?.process?.env ?? {};
const file = path => "vscode-file://vscode-app" + path.split("/").map(encodeURIComponent).join("/");

/** Where the sun and the moon stand, as shares of the picture, and how high (heaven.js of the shell, shortened) */
function sky(now) {
    const R = Math.PI / 180, n = now / 86400000 - 10957.5, lat = 46, lon = -new Date(now).getTimezoneOffset() / 4 - (new Date(now).getMonth() % 11 > 2 ? 15 : 0);
    const e = 23.439 * R, lst = 280.46062 + 360.98564737 * n + lon, phi = lat * R;
    const place = (l, b) => {
        const ra = Math.atan2(Math.sin(l) * Math.cos(e) - Math.tan(b) * Math.sin(e), Math.cos(l)), de = Math.asin(Math.sin(b) * Math.cos(e) + Math.cos(b) * Math.sin(e) * Math.sin(l)), h = lst * R - ra;
        const alt = Math.asin(Math.sin(phi) * Math.sin(de) + Math.cos(phi) * Math.cos(de) * Math.cos(h)) / R;
        const az = (Math.atan2(-Math.cos(de) * Math.sin(h), Math.sin(de) * Math.cos(phi) - Math.cos(de) * Math.cos(h) * Math.sin(phi)) / R + 360) % 360;
        const turn = (az - 180) / 236;
        return { alt, x: 0.5 + 2 * turn * (turn < 0 ? 0.3 : 0.5), y: alt > 0 ? 0.635 - 0.5 * (alt / 68) ** 0.78 : 0.635 - alt * 0.012 };
    };
    const g = (357.529 + 0.98560028 * n) * R, sun = 280.459 + 0.98564736 * n + 1.915 * Math.sin(g) + 0.02 * Math.sin(2 * g);
    const m = (134.963 + 13.064993 * n) * R, f = (93.272 + 13.22935 * n) * R;
    return { sun: place(sun * R, 0), moon: place((218.316 + 13.176396 * n + 6.289 * Math.sin(m)) * R, 5.128 * Math.sin(f) * R) };
}

const mix = (a, b, t) => "#" + [1, 3, 5].map(i => Math.round(parseInt(a.slice(i, i + 2), 16) * (1 - t) + parseInt(b.slice(i, i + 2), 16) * t).toString(16).padStart(2, "0")).join("");
let plate = null, shown = "";

function light() {
    if (!plate) return;
    const { sun, moon } = sky(Date.now()), h = plate.hours, up = Math.max(0, Math.min(1, sun.alt / 10)), dusk = Math.max(0, 1 + sun.alt / 11);
    const own = sun.alt > 0 ? mix(h.low, h.day, up) : sun.alt > -11 ? mix(h.dusk, h.low, dusk) : moon.alt > 0 ? h.moon : h.stars;
    const at = plate.glow ? { x: plate.glow[0], y: plate.glow[1] } : sun.alt > -1 ? sun : sun.alt > -11 ? { x: Math.min(0.9, Math.max(0.1, sun.x)), y: 0.6 } : moon.alt > 0 ? moon : { x: 0.62, y: -0.1 };
    const tinted = mix(own, plate.accentText, 0.34);
    root.style.setProperty("--strix-light", tinted);
    root.style.setProperty("--strix-lit", mix(tinted, plate.accentText, 0.6));
    // One that stands far to the left is turned to the right, as in the apps
    root.style.setProperty("--strix-sun-x", Math.max(0.47, Math.min(1, at.x)).toFixed(3));
    root.style.setProperty("--strix-sun-y", Math.max(0, Math.min(1, at.y)).toFixed(3));
    root.style.setProperty("--strix-night", Math.max(0, Math.min(1, -sun.alt / 10)).toFixed(2));
}

/** The picture as smoked glass blurs it, painted once and small: a blur of the style sheet would be worked out again
 *  with every letter one types */
async function blurred(source) {
    const image = await createImageBitmap(await (await fetch(source)).blob());
    const c = new OffscreenCanvas(256, Math.round(256 * image.height / image.width)), pen = c.getContext("2d");
    pen.filter = "blur(4px) saturate(1.15)";
    pen.drawImage(image, -12, -12, c.width + 24, c.height + 24);
    return URL.createObjectURL(await c.convertToBlob({ type: "image/png" }));
}

async function look() {
    try { plate = await (await fetch(file(env.STRIX_CODE_THEME + "/plate.json"), { cache: "no-store" })).json(); } catch { return; }
    light();
    // The owl in the colours of the theme, written by the shell beside its tokens
    root.style.setProperty("--strix-mark", `url("${file(`${env.XDG_RUNTIME_DIR}/${env.STRIX_CODE_SESSION}/mark.svg`)}?${Date.now()}")`);
    if (plate.picture === shown) return;
    shown = plate.picture;
    if (!shown) { root.style.removeProperty("--strix-picture"); root.style.removeProperty("--strix-soft"); return; }
    const source = file(shown);
    let soft; try { soft = await blurred(source); } catch { soft = source; }
    if (plate.picture !== shown) return;
    root.style.setProperty("--strix-picture", `url("${source}")`);
    root.style.setProperty("--strix-soft", `url("${soft}")`);
}

// The editor writes its colours into one style element: when that changes, the plate may have changed
let wait;
new MutationObserver(changes => {
    if (!changes.some(c => (c.target.nodeType === 3 ? c.target.parentElement : c.target)?.classList?.contains("contributedColorTheme") || [...c.addedNodes].some(n => n.classList?.contains("contributedColorTheme")))) return;
    clearTimeout(wait); wait = setTimeout(look, 30);
}).observe(document.head, { childList: true, subtree: true, characterData: true });
look();
setInterval(light, 60000);

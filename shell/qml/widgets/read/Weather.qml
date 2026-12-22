// The weather from Open-Meteo (open-meteo.com): free, without an account and without a key. It is
// asked only while a weather widget with a place stands on the desktop, every half hour, and the
// question holds nothing but the coordinates of that place, rounded to a tenth of a degree (about
// ten kilometres). A name typed into the options goes to the same service once, when Enter is
// pressed, to find its coordinates. The last answers are kept in ~/.cache/strix/weather.json, so
// a restart asks nothing and without a network the last one still shows.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Reader {
    id: root

    /// By place ("47.4,8.5"): the answer as `read` below returns it, with `at`, when it was given
    property var answers: ({})
    /// Places on the desktop and how many widgets show each
    property var wanted: ({})
    /// Places whose last question failed
    property var failed: ({})

    function key(lat, lon) { return (Math.round(lat * 10) / 10).toFixed(1) + "," + (Math.round(lon * 10) / 10).toFixed(1) }
    function follow(place) {
        if (place === "") return
        root.wanted[place] = (root.wanted[place] || 0) + 1
        if (cache.done) root.look()
    }
    function leave(place) { if (root.wanted[place]) root.wanted[place] -= 1 }

    readonly property int fresh: 30 * 60 * 1000
    property var asking: ({})
    function look() {
        const now = Date.now()
        for (const place in root.wanted) {
            const had = root.answers[place]
            if (root.wanted[place] > 0 && !(had && now - had.at < root.fresh) && !root.asking[place]) root.ask(place)
        }
    }
    // Every five minutes a look whether an answer is old: after sleep, or with the network back
    Timer { interval: 300000; running: root.on; repeat: true; onTriggered: root.look() }

    function get(address, done) {
        const x = new XMLHttpRequest()
        x.onreadystatechange = () => {
            if (x.readyState !== XMLHttpRequest.DONE) return
            let r = null
            if (x.status === 200) try { r = JSON.parse(x.responseText) } catch (e) {}
            done(r)
        }
        x.open("GET", address)
        x.send()
    }
    function ask(place) {
        const p = place.split(",")
        root.asking[place] = true
        root.get("https://api.open-meteo.com/v1/forecast?latitude=" + p[0] + "&longitude=" + p[1]
            + "&current=temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m,relative_humidity_2m"
            + "&hourly=temperature_2m,precipitation_probability,weather_code,is_day"
            + "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"
            + "&timezone=auto&timeformat=unixtime&forecast_days=7", r => {
            delete root.asking[place]
            const said = root.read(r)
            const failed = Object.assign({}, root.failed)
            if (said) delete failed[place]; else failed[place] = true
            root.failed = failed
            if (!said) return
            root.answers = Object.assign({}, root.answers, { [place]: said })
            cache.setText(JSON.stringify(root.answers) + "\n")
        })
    }
    /// What Open-Meteo said, as the widgets need it; temperatures in degrees Celsius
    function read(r) {
        if (!r || !r.current || !r.hourly || !r.daily) return null
        const c = r.current, h = r.hourly, d = r.daily
        return {
            at: Date.now(), zone: r.utc_offset_seconds || 0,
            now: { heat: c.temperature_2m, feels: c.apparent_temperature, code: c.weather_code, day: c.is_day === 1, wind: c.wind_speed_10m, damp: c.relative_humidity_2m },
            hours: h.time.map((t, i) => ({ at: t * 1000, heat: h.temperature_2m[i], rain: h.precipitation_probability[i] || 0, code: h.weather_code[i], day: h.is_day[i] === 1 })),
            days: d.time.map((t, i) => ({ at: t * 1000, code: d.weather_code[i], high: d.temperature_2m_max[i], low: d.temperature_2m_min[i], rain: d.precipitation_probability_max[i] || 0, rise: d.sunrise[i] * 1000, set: d.sunset[i] * 1000 }))
        }
    }
    /// The places with this name: { name, area, lat, lon }
    function search(name, done) {
        root.get("https://geocoding-api.open-meteo.com/v1/search?count=6&language=en&format=json&name=" + encodeURIComponent(name.trim()), r => {
            done(r ? (r.results || []).map(p => ({ name: p.name, area: [p.admin1, p.country].filter(x => x && x !== p.name).join(", "), lat: p.latitude, lon: p.longitude })) : null)
        })
    }

    /// The words and the symbol for a code of the weather (WMO 4677)
    function words(code) {
        return code === 0 ? "Clear" : code === 1 ? "Mostly clear" : code === 2 ? "Partly cloudy" : code === 3 ? "Overcast" : code <= 48 ? "Fog"
            : code <= 55 ? "Drizzle" : code <= 57 ? "Freezing drizzle" : code === 61 ? "Light rain" : code === 63 ? "Rain" : code === 65 ? "Heavy rain" : code <= 67 ? "Freezing rain"
            : code === 71 ? "Light snow" : code === 73 ? "Snow" : code <= 77 ? "Heavy snow" : code === 80 ? "Light showers" : code <= 82 ? "Showers" : code <= 86 ? "Snow showers"
            : code === 95 ? "Thunderstorm" : "Thunderstorm, hail"
    }
    function symbol(code, day) {
        return code === 0 ? (day ? "sun" : "moon") : code <= 2 ? (day ? "cloud-sun" : "cloud-moon") : code === 3 ? "cloud" : code <= 48 ? "cloud-fog" : code <= 57 ? "cloud-drizzle"
            : code <= 67 ? "cloud-rain" : code <= 77 ? "cloud-snow" : code <= 82 ? "cloud-rain" : code <= 86 ? "cloud-snow" : "cloud-lightning"
    }

    FileView {
        id: cache
        property bool done: false
        path: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/strix/weather.json"
        printErrors: false
        onLoaded: { if (!done) { try { root.answers = JSON.parse(text()) } catch (e) {} done = true; root.look() } }
        onLoadFailed: { Quickshell.execDetached(["mkdir", "-p", path.replace(/\/[^\/]*$/, "")]); done = true; root.look() }
    }
}

// The Markdown of the Strix app (shell/qml/StrixAppMarkdown.js): its blocks, its links, the tree of
// the docs; and when a to-do is overdue (ApDue.js). node strix-app.js StrixAppMarkdown.js ApDue.js
const fs = require("fs"), path = require("path"), os = require("os")
const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "strix-app-")), "markdown.js")
fs.writeFileSync(file, fs.readFileSync(process.argv[2], "utf8").replace(/^\.pragma library$/m, ""))
const md = require(file)
let passed = 0, failed = 0
function is(what, got, want) {
    const a = JSON.stringify(got), b = JSON.stringify(want)
    if (a === b) passed++; else { failed++; console.log("FAIL " + what + "\n  got  " + a + "\n  want " + b) }
}
const kinds = s => md.blocks(s).map(b => b.type)

is("blocks in order", kinds("# A\n\nText\nover two lines\n\n- one\n- two\n  more\n\n1. a\n\n> said\n\n---\n\n```sh\nls\n```"), ["heading", "text", "list", "list", "quote", "rule", "code"])
is("front matter is left out", md.blocks("---\ntitle: x\n---\nHello"), [{ type: "text", text: "Hello" }])
is("dashes without an end are a rule", kinds("---\nHello"), ["rule", "text"])
is("code keeps its lines and marks", md.blocks("```nix\n# not a heading\n\n  a | b\n```")[0], { type: "code", lang: "nix", text: "# not a heading\n\n  a | b" })
is("four spaces in are code", md.blocks("Text\n\n    { a = 1;\n\n      # b\n    }\n\nafter"), [{ type: "text", text: "Text" }, { type: "code", lang: "", text: "{ a = 1;\n\n  # b\n}" }, { type: "text", text: "after" }])
is("a line that goes on is no code", kinds("one\n    two"), ["text"])
is("an open fence ends with the page", md.blocks("```\nabc")[0].text, "abc")
is("a list keeps what is under its items", md.blocks("- a\n\n  under a\n- b\n\nafter").map(b => b.type), ["list", "text"])
is("code under an item stands by itself, and the list goes on", md.blocks("1. one\n\n   ```sh\n   ls\n     -a\n   ```\n\n   and then\n2. two\n   more"),
    [{ type: "list", text: "1. one" }, { type: "code", lang: "sh", text: "ls\n  -a", inset: true }, { type: "text", text: "and then", inset: true }, { type: "list", text: "2. two\n   more" }])
is("another mark is another list", kinds("- a\n- b\n\n1. c"), ["list", "list"])
is("a list inside a list stays with it", kinds("- a\n  1. b\n- c"), ["list"])
is("a heading ends a list", kinds("- a\n# B"), ["list", "heading"])
is("a table", md.blocks("| Name | GiB |\n|---|---:|\n| a \\| b | 1.5 |\n| `x|y` | 2 |\n\nend")[0],
    { type: "table", head: ["Name", "GiB"], rows: [["a | b", "1.5"], ["`x|y`", "2"]], numeric: [false, true] })
is("money and sizes are numbers in a table, a date is not", md.blocks("| What | Size | Per month | Since |\n|---|---|---|---|\n| Logs | 21 GB | Fr. 0.90 | 3 May |\n| **Together** | **1.2 TB** | **Fr. 1.60** | 4 May |")[0].numeric,
    [false, true, true, false])
is("a short row is filled up", md.blocks("| a | b |\n|---|---|\n| 1 |")[0].rows, [["1", ""]])
is("a bar in a sentence is no table", kinds("this | that\nand more"), ["text"])
is("headings twice", md.blocks("## Order\n## Order").map(b => b.anchor), ["order", "order-1"])
is("an anchor as on Forgejo", md.anchor("Order after the backend (decided on 18.12.2026)"), "order-after-the-backend-decided-on-18122026")
is("nothing is no block", md.blocks(""), [])

is("a key leads to its thing", md.linked("See TODO-12, NOTE-3.", "", ""), "See [TODO-12](item:TODO-12), [NOTE-3](item:NOTE-3).")
is("a host is no key", md.linked("DEG-CI-01 and AST-9-x", "", ""), "DEG-CI-01 and AST-9-x")
is("a key in code or in a link stays", md.linked("`TODO-1` [TODO-2](https://x.y)", "i/r", "a.md"), "`TODO-1` [TODO-2](https://x.y)")
is("a page beside this one", md.target("../decisions.md#order", "infra/StrixPlan", "homelab/app/strix-app.md"), "doc:infra/StrixPlan/homelab/decisions.md#order")
is("a folder is its first page", md.target("strix/", "infra/StrixPlan", "README.md"), "doc:infra/StrixPlan/strix/README.md")
is("a place on this page", md.target("#here", "i/r", "a/b.md"), "doc:i/r/a/b.md#here")
is("the web stays the web", md.target("https://x.y/z.md", "i/r", "a.md"), "https://x.y/z.md")
is("a link back to its page", md.page("doc:infra/StrixPlan/homelab/roadmap.md#order"), { repo: "infra/StrixPlan", path: "homelab/roadmap.md", anchor: "order" })
is("a page with a space", md.page(md.target("Phase%204.md", "i/r", "a.md")), { repo: "i/r", path: "Phase 4.md", anchor: "" })
is("no page", md.page("https://x.y"), null)

is("titles", ["network-concept.md", "README.md", "strix/README.md", "02-machine-config.md"].map(md.title), ["Network concept", "Overview", "Strix", "Machine config"])
is("the tree", md.tree(["homelab/roadmap.md", "README.md", "homelab/README.md", "homelab/app/overview.md", "b.md"]).map(r => [r.depth, r.name, r.path, r.folder]), [
    [0, "Overview", "README.md", ""], [0, "B", "b.md", ""], [0, "Homelab", "homelab/README.md", "homelab/"],
    [1, "Roadmap", "homelab/roadmap.md", ""], [1, "App", "", "homelab/app/"], [2, "Overview", "homelab/app/overview.md", ""]])

const look = { link: "#f00", code: "#111", mono: "M" }, bare = h => h.replace(/ style="[^"]*"/g, "").replace(/&#8202;/g, "")
const line = s => bare(md.html(s, look))
is("marks", line("**bold** and *slanted*, _too_, ~~gone~~"), "<b>bold</b> and <i>slanted</i>, <i>too</i>, <s>gone</s>")
is("marks in a name stay", line("snake_case_name and 2 * 3 * 4"), "snake_case_name and 2 * 3 * 4")
is("code has no marks", line("run `a **b** <c>` now"), "run <span>a&nbsp;**b**&nbsp;&lt;c&gt;</span> now")
is("a link", line("see [the **plan**](doc:i/r/a.md)"), 'see <a href="doc:i/r/a.md">the <b>plan</b></a>')
is("code in a link", line("[`x`](https://a.b)"), '<a href="https://a.b"><span>x</span></a>')
is("a bare address", line("at https://a.b/c."), 'at <a href="https://a.b/c">a.b/c</a>.')
is("nothing of a page is markup", line("<script>x</script> & <b>"), "&lt;script&gt;x&lt;/script&gt; &amp; &lt;b&gt;")
is("the first words", md.brief("## Where\n\n- in **the** hall\n- there\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nAnd so on."), "in the hall, there. And so on.")
is("the first words of sentences", md.brief("Less text.\n\nBeside the battery.\n\n1. one.\n2. two"), "Less text. Beside the battery. one, two")
is("a list in a list", bare(md.list("- a\n  more\n  - b\n- [x] c\n\n  under", look)), "<ul><li>a more<ul><li>b</li></ul></li><li>\u2611 c<br>under</li></ul>")
is("a list that counts", bare(md.list("3. a\n4. b", look)), '<ol start="3"><li>a</li><li>b</li></ol>')

const pages = ["README.md", "homelab/README.md", "homelab/app/overview.md", "homelab/app/strix-app.md", "processes/a/one.md"]
is("a page is itself", md.place(pages, "homelab/app/strix-app.md"), "homelab/app/strix-app.md")
is("a folder without a page of its own opens with its first", md.place(pages, "homelab/app/README.md"), "homelab/app/overview.md")
is("also one folder further down", md.place(pages, "processes/README.md"), "processes/a/one.md")
is("a folder of pictures has nothing to read", md.place(pages, "homelab/img/README.md"), "")
is("a page that is gone stays gone", md.place(pages, "homelab/gone.md"), "")
is("an address on Forgejo is a page", md.onForge("https://git.strix-lab.ch/infra/StrixLAB-Docs/src/branch/main/setup/run.md#a"), { repo: "infra/StrixLAB-Docs", branch: "main", path: "setup/run.md", anchor: "a" })
is("another address is not", md.onForge("https://git.strix-lab.ch/infra/StrixLAB-Docs/commits/branch/main"), null)

// Without exports of its own: they are named here
const due = new Function(fs.readFileSync(process.argv[3], "utf8").replace(/^\.pragma library$/m, "") + "\nreturn { endOf, wholeDay, overdue }")()
const on = (d, h, m) => new Date(2026, 11, d, h || 0, m || 0), end = due.endOf(on(22, 9)).toISOString()
is("a to-do for a day has no hour", due.wholeDay(end), true)
is("one for an hour has it", due.wholeDay(on(22, 9).toISOString()), false)
is("it stands on its day", new Date(end).toDateString(), on(22).toDateString())
is("it is not overdue on the evening of its day", due.overdue(end, on(22, 20, 48)), false)
is("nor for one who only compares times", new Date(end) < on(22, 20, 48), false)
is("it is on the next day", due.overdue(end, on(23, 0, 1)), true)
is("an hour of today can be over", due.overdue(on(22, 18).toISOString(), on(22, 20, 48)), true)
is("without a date nothing is overdue", due.overdue(null, on(22)), false)

console.log(passed + " passed, " + failed + " failed")
process.exit(failed ? 1 : 0)

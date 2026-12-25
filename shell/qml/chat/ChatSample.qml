// What the drafts of the chat show: made up, to judge the look and the ways through it. The real
// store takes its place with the same properties.
import QtQuick

QtObject {
    id: root

    property string view: "talk"
    property var file: null
    property var who: ["glados"]
    property string title: "A second copy of DEG-HV-02"
    property string talk: "t1"
    property string cost: "Fr. 1.80"
    property var turns: []
    property var remarks: []
    property var attached: []
    property string typed: ""
    property string hint: "Write to GLaDOS"
    property string model: "Automatic"
    property bool writing: false
    property var paused: null
    property var screen: null
    property string job: ""
    property var open: []

    readonly property var staff: [
        { id: "glados", name: "GLaDOS" }, { id: "wheatley", name: "Wheatley", working: true }, { id: "anxiety", name: "Anxiety" }, { id: "anger", name: "Anger", waiting: 1 },
        { id: "morality", name: "Morality" }, { id: "curiosity", name: "Curiosity" }, { id: "space", name: "Space" }, { id: "adventure", name: "Adventure" },
        { id: "turrets", name: "Turrets" }, { id: "atlas", name: "Atlas", paused: true }, { id: "pbody", name: "P-body" }
    ]
    readonly property var projects: [{ id: "backup", name: "Backup" }, { id: "chat", name: "Chat app" }, { id: "flat", name: "Moving flat" }]
    readonly property var talks: [
        { id: "t1", who: "glados", title: "A second copy of DEG-HV-02", when: "now" },
        { id: "t2", who: "anger", title: "DEG-CI-01 is down", when: "09:14" },
        { id: "t3", who: "wheatley", title: "Slides for the course", when: "08:50" },
        { id: "t4", who: "anxiety", title: "Bills until New Year", when: "Thu" },
        { id: "t5", who: "atlas", title: "Test of the calendar", when: "Thu" },
        { id: "t6", who: "curiosity", title: "What is Matter?", when: "Wed" },
        { id: "t7", who: "adventure", title: "Server for the holidays", when: "Tue" },
        { id: "t8", who: "glados", title: "Read the lease", when: "Mon" },
        { id: "t9", who: "space", title: "What fills the pool", when: "18 Dec" }
    ]
    readonly property var project: ({
        id: "backup", name: "Backup", staff: ["glados", "space", "pbody"],
        told: "Nothing leaves the house unencrypted. A backup counts only after it was restored once. Costs are named per month, in francs. Changes to the servers go through StrixLAB, never by hand.",
        files: [{ name: "backup-plan.md", note: "today" }, { name: "sizes.csv", note: "today" }, { name: "restore-log.md", note: "Mon" }],
        talks: [{ who: "glados", title: "A second copy of DEG-HV-02", when: "now" }, { who: "space", title: "What fills the pool", when: "18 Dec" }, { who: "pbody", title: "Restore DEG-DB-01 as a test", when: "17 Dec" }, { who: "glados", title: "Which storage, and where", when: "12 Dec" }],
        path: "infra/Projects, folder backup"
    })

    readonly property string answer: "Nothing on DEG-HV-02 exists twice. I had assumed that was one of your experiments.\n\nWhat is worth a second copy comes to 38 GB. The rest can be built again from Git.\n\n- **Every night:** the logs of DEG-LOG-01 and the index of DEG-IDX-01\n- **Never:** the Nix store and the build cache of DEG-CI-01\n\nIt is encrypted on the machine before it leaves, and goes to the storage DEG-HV-01 already uses. Getting everything back takes about two hours. You asked for two pages at most. It is one and a half."
    readonly property var plan: ({
        name: "backup-plan.md", note: "2 versions", version: 2, versions: 2, changed: "The costs moved to the top",
        text: "# Second copy of DEG-HV-02\n\n| What | Size | Per month |\n|---|---|---|\n| Logs, 30 days | 21 GB | Fr. 0.90 |\n| Search index | 17 GB | Fr. 0.70 |\n| **Together** | **38 GB** | **Fr. 1.60** |\n\n## What is copied\n\nThe logs of the last 30 days and the search index, every night at 03:30. The Nix store and the build cache stay out: both are built again from Git.\n\n## How it leaves the house\n\nEach copy is encrypted on DEG-HV-02. The key lies in Proton Pass and on paper, never beside the copy.\n\n## The way back\n\n1. Install DEG-HV-02 from the stick\n2. Fetch the last copy and unpack it\n3. Deploy from StrixLAB\n\nPlanned time: two hours. It counts once it was done for real.",
        remarks: [{ quote: "every night at 03:30", note: "" }]
    })
    readonly property var steps: [{ text: "Read the disks of DEG-HV-02 in StrixLAB", took: "2 s" }, { text: "Asked Beszel for the sizes", took: "3 s" }, { text: "Looked up what DEG-HV-01 sends out", took: "4 s" }, { text: "Wrote backup-plan.md", took: "11 s" }]
    readonly property var asked: ({ who: "me", text: "DEG-HV-02 has no copy outside the house. Write me a plan, two pages at most, with what it costs per month." })

    function play(name) {
        view = "talk"; file = null; who = ["glados"]; title = "A second copy of DEG-HV-02"; talk = "t1"; cost = "Fr. 1.80"
        remarks = []; attached = []; typed = ""; hint = "Write to GLaDOS"; writing = false; paused = null; screen = null
        const marks = [{ quote: "the logs of DEG-LOG-01", note: "30 days are enough" }, { quote: "about two hours", note: "Can we try that once, before I rely on it?", writing: true }]
        if (name === "talk") {
            remarks = marks
            typed = "And put the costs at the top."
            turns = [asked, { who: "glados", text: answer, steps: steps, took: "20 s", files: [plan], remarks: marks, after: true }]
        } else if (name === "file") {
            file = plan
            cost = "Fr. 2.10"
            remarks = [{ quote: "every night at 03:30", note: "The PC is often still on then. Rather 05:00?" }]
            turns = [asked, { who: "glados", text: answer, steps: steps, took: "20 s", files: [plan] },
                { who: "me", passages: marks, text: "And put the costs at the top." },
                { who: "glados", text: "Done. The logs stop at 30 days, which saves you 40 centimes. Spend them wisely.\n\nP-body can try the way back on an empty container this evening. It needs no yes from you, only patience.", steps: steps.slice(0, 2), took: "9 s", files: [plan], after: true }]
        } else if (name === "several") {
            who = ["anger", "wheatley", "glados"]; title = "DEG-CI-01 is down"; talk = "t2"; cost = "Fr. 3.40"; hint = "Write to all three, or to one with @"
            paused = { who: "atlas", cost: "Fr. 7.05", left: "It was fixing the test of the calendar." }
            turns = [{ who: "me", text: "@Anger what happened? @Wheatley can you get it going again?" },
                { who: "anger", text: "The disk is full! 20 of 20 GB! Since 09:02! Old build results. Nobody cleans up here. Delete them!", steps: [{ text: "Read the log of DEG-CI-01", took: "2 s" }], took: "2 s" },
                { who: "wheatley", text: "Right, okay, found them. Fourteen gigabytes, all of it old. I can delete that. Well, I can once you say so, that is how it works, apparently.", steps: [{ text: "Looked", took: "2 s" }, { text: "Counted", took: "3 s" }], took: "5 s",
                  asks: { title: "Delete 14.2 GB of old build results on DEG-CI-01", text: "The newest three of every repository stay. The builds that wait start again afterwards.", verb: "Delete them" } }]
        } else if (name === "project") {
            view = "project"; hint = "Start a chat in this project"
        } else if (name === "first") {
            view = "new"; who = ["space"]; talk = ""; hint = "Write to the Space Core"
            job = "Looks after storage: the pools of both hosts, the backups, what grows and why. Speaks up when a disk fills."
            open = [{ title: "What fills the pool", when: "18 Dec" }, { title: "Photos off the phone", when: "9 Dec" }]
        } else if (name === "screen") {
            who = ["wheatley"]; title = "Slides for the course"; talk = "t3"; cost = "Fr. 2.90"; hint = "Write to Wheatley, he reads it between two steps"; writing = true
            screen = { who: "wheatley", picture: "file:///home/livio/homelab/wt/pictures/evaluation/nautilus.png", x: 0.42, y: 0.38, tint: "#3a9dff",
                log: [{ at: "09:21", text: "Looks for the pictures in the project" }, { at: "09:20", text: "Made slide 6, the network" }, { at: "09:18", text: "Read notes.md and the two videos" }, { at: "09:16", text: "Opened the slides of last time" }] }
            file = { name: "screen" }
            turns = [{ who: "me", text: "Make ten slides out of the notes and the two videos. Look like the ones from last time." },
                { who: "wheatley", text: "Brilliant, ten slides, I can count to ten. I watched both videos. Twice, the second one, because I liked it. Slides one to six are there, have a look if you want, or do not, no pressure.", steps: [{ text: "Working on slide 7", took: "" }], files: [{ name: "course.pptx", note: "6 of 10" }], writing: true },
                ]
        }
    }
}

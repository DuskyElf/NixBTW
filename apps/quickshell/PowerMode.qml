// Power mode pill. A small bottom-center card that reads /run/power-mode.state,
// the root-written 0644 status file apps/power/power.sh replaces at each step.
// It shows the mode name the moment the starter writes "starting", the current
// step while the unit works, a brief success, and a longer red failure with the
// detail (holder pid:name pairs included). No IPC and no process spawn: the
// keybind runs root's power.sh and this only watches the file.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: root

    property bool open: false
    property string mode: ""
    property string phase: ""
    property string step: ""
    property string detail: ""
    property string lastContent: ""

    readonly property string statePath: "/run/power-mode.state"
    readonly property bool failure: root.phase === "failed"
    readonly property string titleText: {
        if (root.mode === "")
            return ""
        const label = root.modeLabel(root.mode)
        return root.failure ? label + " failed" : label
    }
    readonly property string bodyText: {
        if (root.phase === "success")
            return root.step !== "" ? root.prettyStep(root.step)
                 : "Switched to " + root.modeLabel(root.mode)
        if (root.phase === "failed")
            return root.detail !== "" ? root.detail
                 : root.step !== "" ? root.prettyStep(root.step) : "Switch failed"
        if (root.phase === "starting")
            return "Starting"
        return root.prettyStep(root.step)
    }

    function modeLabel(m) {
        if (m === "ultra-powersave")
            return "Ultra Powersave"
        if (m === "powersave")
            return "Powersave"
        if (m === "performance")
            return "Performance"
        return m
    }

    // Strip the log prefixes ("step start: ", "step finish: ", "step: ") so
    // the pill shows the action instead of the journal tag.
    function prettyStep(s) {
        let t = String(s || "").trim()
        const match = t.match(/^step (start|finish|fail)?:\s*(.*)$/)
        if (match && match[2] !== undefined && match[2].length > 0)
            t = match[2]
        return t
    }

    function apply(content) {
        const text = String(content || "")
        if (text === root.lastContent)
            return
        root.lastContent = text
        const fields = {}
        const lines = text.split("\n")
        for (let i = 0; i < lines.length; ++i) {
            const line = lines[i].trim()
            if (line.length === 0)
                continue
            const eq = line.indexOf("=")
            if (eq <= 0)
                continue
            fields[line.slice(0, eq)] = line.slice(eq + 1)
        }
        const state = String(fields["state"] || "").trim()
        const mode = String(fields["mode"] || "").trim()
        const label = String(fields["step"] || "").trim()
        const extra = String(fields["detail"] || "").trim()
        if (state !== "starting" && state !== "working"
                && state !== "success" && state !== "failed") {
            root.open = false
            return
        }
        if (mode === "" || mode === "none") {
            root.open = false
            return
        }
        root.mode = mode
        root.phase = state
        root.step = label
        root.detail = extra
        root.open = true
        if (state === "success") {
            hideTimer.interval = 2200
            hideTimer.restart()
        } else if (state === "failed") {
            hideTimer.interval = 12000
            hideTimer.restart()
        } else {
            hideTimer.stop()
        }
    }

    visible: root.open
    color: "transparent"
    anchors {
        bottom: true
        left: true
        right: true
    }
    margins {
        bottom: 72
    }
    implicitHeight: card.height + 20
    exclusionMode: ExclusionMode.Ignore
    focusable: false
    mask: Region {}

    WlrLayershell.namespace: "power-mode"
    WlrLayershell.layer: WlrLayer.Overlay

    Rectangle {
        id: card
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(380, Math.max(180, root.width - 32))
        height: content.implicitHeight + 20
        radius: 8
        color: "#cc1d2021"
        border.color: root.failure ? "#fb4934" : "#3c3836"
        border.width: 1

        Column {
            id: content
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                margins: 10
            }
            spacing: 4

            Text {
                width: parent.width
                text: root.titleText
                horizontalAlignment: Text.AlignHCenter
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 14
                font.weight: Font.Bold
                color: "#ebdbb2"
                textFormat: Text.PlainText
            }

            Text {
                width: parent.width
                visible: root.bodyText !== ""
                text: root.bodyText
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: root.failure ? 4 : 2
                elide: Text.ElideRight
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 12
                color: root.failure ? "#fb4934"
                     : root.phase === "success" ? "#b8bb26" : "#d4be98"
                textFormat: Text.PlainText
            }
        }
    }

    FileView {
        id: state
        path: root.statePath
        watchChanges: true
        printErrors: false

        onFileChanged: state.reload()
        onLoaded: root.apply(state.text())
    }

    // The status file is replaced by mv, so poll slowly as a backstop in case
    // a rename swaps the inode the watch was attached to. Same content is
    // ignored by apply(), so this never restarts the hide timer.
    Timer {
        interval: 2000
        running: true
        repeat: true
        onTriggered: state.reload()
    }

    Timer {
        id: hideTimer
        onTriggered: root.open = false
    }
}

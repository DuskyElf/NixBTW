// Dictation vocabulary editor, opened from Mod+Shift+Space through
// `quickshell ipc call vocab toggle`.
//
// The vocabulary file is the only state. Home Manager seeds it and
// apps/voxtype.nix watches it: a write re-renders the daemon's config and
// restarts voxtype, so a term added here reaches the next recording without a
// rebuild. The panel stays in the always-running Quickshell instance (the
// wallpaper overlay's config) so opening it costs no process start.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: root

    // Toggled over IPC. The window only exists on screen while true.
    property bool open: false
    property var terms: []
    property bool saving: false
    property string status: ""

    visible: root.open
    color: "transparent"
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    focusable: true

    WlrLayershell.namespace: "voxtype-vocabulary"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive
                                           : WlrKeyboardFocus.None

    readonly property string vocabPath: {
        const base = Quickshell.env("XDG_CONFIG_HOME")
        const home = Quickshell.env("HOME")
        const rootDir = base && base.length > 0 ? base : home + "/.config"
        return rootDir + "/voxtype/vocabulary.txt"
    }

    // Same normalization the config renderer applies: trimmed, runs of
    // whitespace collapsed to one space, duplicates compared case-insensitively.
    function parse(content) {
        const seen = new Set()
        const out = []
        const lines = (content || "").split("\n")
        for (let i = 0; i < lines.length; ++i) {
            const term = lines[i].trim().replace(/\s+/g, " ")
            if (term.length === 0) continue
            const key = term.toLowerCase()
            if (seen.has(key)) continue
            seen.add(key)
            out.push(term)
        }
        return out
    }

    function show() {
        root.open = true
        root.status = ""
    }

    function hide() {
        root.open = false
    }

    function toggle(): string {
        if (root.open)
            root.hide()
        else
            root.show()
        return root.open ? "open" : "closed"
    }

    function add() {
        const result = root.addTerm(input.text)
        if (result !== "empty")
            input.text = ""
    }

    // Returns "added", "duplicate" or "empty" for the input field.
    function addTerm(text): string {
        const term = String(text || "").trim().replace(/\s+/g, " ")
        if (term.length === 0)
            return "empty"
        for (let i = 0; i < root.terms.length; ++i) {
            if (root.terms[i].toLowerCase() === term.toLowerCase()) {
                root.status = "\"" + term + "\" is already listed"
                return "duplicate"
            }
        }
        root.write(root.terms.concat([term]))
        return "added"
    }

    function remove(term) {
        const existed = root.terms.indexOf(term) >= 0
        root.write(root.terms.filter(function(t) { return t !== term }))
        return existed ? "removed" : "missing"
    }

    function write(next) {
        root.terms = next
        root.saving = true
        root.status = ""
        vocabFile.setText(next.length > 0 ? next.join("\n") + "\n" : "")
    }

    FileView {
        id: vocabFile
        path: root.vocabPath
        watchChanges: true
        printErrors: false

        // The in-memory list is authoritative while a write is in flight; a
        // reload that lands before the save completes would otherwise revert
        // the term on screen. External edits are picked up once it is saved.
        onLoaded: {
            if (!root.saving)
                root.terms = root.parse(text())
        }
        onFileChanged: {
            if (!root.saving)
                vocabFile.reload()
        }
        onSaved: {
            root.saving = false
            root.status = "Saved. voxtype is restarting..."
        }
        onSaveFailed: {
            root.saving = false
            root.status = "Could not write " + root.vocabPath
        }
    }

    onOpenChanged: {
        if (root.open)
            Qt.callLater(function() { input.forceActiveFocus() })
    }

    // Dim the desktop and close on a click outside the card.
    Rectangle {
        anchors.fill: parent
        color: "#99000000"

        MouseArea {
            anchors.fill: parent
            onClicked: root.hide()
        }
    }

    Rectangle {
        id: card
        width: Math.min(760, parent.width - 80)
        height: Math.min(620, parent.height - 80)
        anchors.centerIn: parent
        radius: 12
        color: "#1d2021"
        border.width: 2
        border.color: "#e78a4e"
        focus: true

        Keys.onEscapePressed: root.hide()

        // Clicks on the card's padding must not reach the scrim below.
        MouseArea {
            anchors.fill: parent
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    text: "Dictation vocabulary"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 20
                    font.bold: true
                    color: "#ebdbb2"
                }

                Text {
                    text: "Esc"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 12
                    color: "#a89984"
                }
            }

            Text {
                Layout.fillWidth: true
                text: "Whisper reads these as context, so names and jargon keep their spelling. Enter adds a term; click one to remove it."
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 12
                color: "#a89984"
                wrapMode: Text.WordWrap
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                radius: 8
                color: "#282828"
                border.width: 1
                border.color: input.activeFocus ? "#e78a4e" : "#504945"

                Text {
                    anchors {
                        left: parent.left
                        leftMargin: 12
                        right: parent.right
                        rightMargin: 12
                        verticalCenter: parent.verticalCenter
                    }
                    visible: input.text.length === 0
                    text: "New term, e.g. heartbeat.md"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 15
                    color: "#7c6f64"
                }

                TextInput {
                    id: input
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 15
                    color: "#ebdbb2"
                    selectionColor: "#e78a4e"
                    selectedTextColor: "#1d2021"
                    clip: true
                    focus: true

                    onAccepted: root.add()
                    Keys.onEscapePressed: root.hide()
                }
            }

            RowLayout {
                Layout.fillWidth: true

                Text {
                    Layout.fillWidth: true
                    text: root.terms.length + (root.terms.length === 1 ? " term" : " terms")
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 12
                    color: "#a89984"
                }

                Text {
                    text: root.saving ? "Saving..." : root.status
                    visible: root.saving || root.status.length > 0
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 12
                    color: root.status.indexOf("Could not") === 0 ? "#ea6962" : "#a9b665"
                }
            }

            ListView {
                id: list
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 2
                model: root.terms

                delegate: Rectangle {
                    required property string modelData

                    width: list.width
                    height: 34
                    radius: 6
                    color: hover.hovered ? "#32302f" : "transparent"

                    Text {
                        anchors {
                            left: parent.left
                            leftMargin: 10
                            right: removeMark.left
                            rightMargin: 10
                            verticalCenter: parent.verticalCenter
                        }
                        text: modelData
                        elide: Text.ElideRight
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 14
                        color: "#d4be98"
                    }

                    Text {
                        id: removeMark
                        anchors {
                            right: parent.right
                            rightMargin: 12
                            verticalCenter: parent.verticalCenter
                        }
                        text: "x"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 14
                        color: hover.hovered ? "#ea6962" : "#7c6f64"
                    }

                    MouseArea {
                        id: hover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.remove(modelData)
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: root.terms.length === 0
                    text: "No terms yet."
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 13
                    color: "#7c6f64"
                }
            }

            Text {
                Layout.fillWidth: true
                text: root.vocabPath
                elide: Text.ElideMiddle
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 11
                color: "#665c54"
            }
        }
    }
}

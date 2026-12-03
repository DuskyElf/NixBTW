// The brightness, volume, screenpad, and colour-temperature readout the
// keybinds show instead of a notification. A hairline meter hanging off the
// right edge: a glyph above says which device is moving, the number below says
// how far. It slides in from the edge exactly like the notification cards.
//
// Volume, brightness, and screenpad fill a translucent groove white from the
// bottom. Colour temperature instead tints the whole groove warm at the bottom
// and cool at the top, with a white line riding it, and keeps its width: the
// gradient is the scale, so it needs the room to read as one.
//
// Values arrive in a state file written by apps/niri/osd.nix, which changes the
// device and reports what it now reads. The QML stays hardware-agnostic. A
// watched file rather than `quickshell ipc call` because that command starts a
// whole Qt binary (~55ms) to deliver one number, and a scroll notch is exactly
// the event that arrives in bursts.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: root

    // Kept true for the whole fade-out, because unmapping the window would
    // kill the animation. fadeOut sets it back once the pill is gone.
    property bool open: false
    property string kind: "volume"
    property real value: 0
    property bool muted: false

    readonly property bool temperature: root.kind === "temperature"
    readonly property real fraction: {
        if (root.temperature)
            return Math.max(0, Math.min(1, (root.value - 1000) / 9000))
        return Math.max(0, Math.min(1, root.value / 100))
    }

    // Which device the bar is moving: a speaker that empties as the level
    // drops, a sun for the panel, a second screen for the screenpad, and a
    // thermometer for colour temperature.
    readonly property string glyph: {
        if (root.kind === "volume")
            return root.muted || root.value <= 0 ? "\uf026"
                 : root.value < 50 ? "\uf027" : "\uf028"
        if (root.kind === "screenpad")
            return "\uf108"
        if (root.temperature)
            return "\uf2c7"
        return String.fromCodePoint(0xf05a8)
    }

    readonly property string caption: {
        if (root.temperature)
            return Math.round(root.value / 100) * 100 + "K"
        return Math.round(root.value) + "%"
    }

    readonly property string statePath: Quickshell.env("XDG_RUNTIME_DIR") + "/quickshell-osd"

    // 8px of level bar, but 26px of temperature scale: the gradient is the
    // scale, so it needs the width to read.
    readonly property int trackWidth: root.temperature ? 26 : 8
    readonly property int trackHeight: root.temperature ? 260 : 340
    // Room for the temperature marker to overhang the track without being
    // clipped by the surface.
    readonly property int surfaceWidth: 54

    implicitWidth: root.surfaceWidth
    implicitHeight: Math.ceil(stack.implicitHeight) + 32
    visible: root.open
    color: "transparent"
    anchors {
        top: true
        right: true
    }
    margins {
        top: root.screen ? Math.round((root.screen.height - root.implicitHeight) / 2) : 300
        right: 0
    }
    exclusionMode: ExclusionMode.Ignore
    focusable: false
    // Visual only. The empty input region keeps clicks going to whatever sits
    // underneath while the bar is on screen.
    mask: Region {}

    WlrLayershell.namespace: "osd"
    WlrLayershell.layer: WlrLayer.Overlay

    // One update writes "<kind> <value> <muted>" to the state file, in the unit
    // the bar prints: percent, or kelvin for colour temperature. An unknown
    // kind (the "idle" line this file is created with) leaves the bar shut.
    function apply(content) {
        const field = String(content || "").trim().split(/\s+/)
        if (field.length < 3)
            return
        const kind = field[0]
        if (kind !== "volume" && kind !== "brightness" && kind !== "screenpad"
                && kind !== "temperature")
            return
        root.kind = kind
        root.value = Number(field[1])
        root.muted = field[2] === "true"
        root.show()
    }

    function show() {
        hideTimer.restart()

        if (!root.open) {
            root.open = true
            pill.opacity = 0
            pill.x = root.surfaceWidth
            Qt.callLater(function() { slideIn.restart() })
        } else {
            fadeOut.stop()
            slideIn.restart()
        }
    }

    Item {
        id: pill
        width: root.surfaceWidth
        height: root.implicitHeight

        Column {
            id: stack
            width: root.surfaceWidth
            anchors.centerIn: parent
            spacing: 16

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.glyph
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 20
                color: "#ebdbb2"
                opacity: 0.9
            }

            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.trackWidth
                height: root.trackHeight

                // Level: translucent groove with a white fill rising from the
                // bottom.
                Rectangle {
                    id: track
                    anchors.fill: parent
                    visible: !root.temperature
                    radius: width / 2
                    color: "#26ffffff"

                    Rectangle {
                        anchors {
                            left: parent.left
                            right: parent.right
                            bottom: parent.bottom
                        }
                        height: Math.max(root.fraction * track.height,
                                         root.fraction > 0 ? track.width : 0)
                        radius: track.width / 2
                        color: "#ffffff"
                        opacity: root.muted ? 0.35 : 1

                        Behavior on height {
                            NumberAnimation { duration: 80; easing.type: Easing.OutCubic }
                        }
                    }
                }

                // Temperature: the track itself is the scale, warm at the
                // bottom and cool at the top, with a white line wider than the
                // track riding it.
                Rectangle {
                    id: scale
                    anchors.fill: parent
                    visible: root.temperature
                    radius: width / 2
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "#a9c4ff" }
                        GradientStop { position: 0.2; color: "#dfeaff" }
                        GradientStop { position: 0.38; color: "#fff6ea" }
                        GradientStop { position: 0.55; color: "#ffd9b3" }
                        GradientStop { position: 0.8; color: "#ff9a4d" }
                        GradientStop { position: 1.0; color: "#ff5a2e" }
                    }
                }

                Rectangle {
                    id: marker
                    visible: root.temperature
                    width: 40
                    height: 5
                    radius: 2.5
                    color: "#ffffff"
                    x: (parent.width - width) / 2
                    y: Math.max(0, Math.min(scale.height - height,
                                                (1 - root.fraction) * scale.height - height / 2))

                    Behavior on y {
                        NumberAnimation { duration: 80; easing.type: Easing.OutCubic }
                    }
                }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.caption
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 14
                font.weight: Font.Medium
                font.letterSpacing: 0.5
                color: "#ebdbb2"
                opacity: 0.85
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

        // Created up front so the watcher has a path to follow from the first
        // keypress; "idle" is not a kind, so the bar stays shut on it.
        Component.onCompleted: state.setText("idle 0 false\n")
    }

    ParallelAnimation {
        id: slideIn
        NumberAnimation {
            target: pill
            property: "x"
            to: 0
            duration: 260
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: pill
            property: "opacity"
            to: 1
            duration: 180
        }
    }

    ParallelAnimation {
        id: fadeOut
        NumberAnimation {
            target: pill
            property: "x"
            to: root.surfaceWidth
            duration: 220
            easing.type: Easing.InCubic
        }
        NumberAnimation {
            target: pill
            property: "opacity"
            to: 0
            duration: 160
        }
        onFinished: root.open = false
    }

    Timer {
        id: hideTimer
        interval: 1100
        onTriggered: {
            if (root.open)
                fadeOut.restart()
        }
    }
}

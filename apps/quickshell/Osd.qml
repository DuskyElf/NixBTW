// The brightness, volume, screenpad, and colour-temperature readout the
// keybinds show instead of a notification. A slim vertical pill hugging the
// right edge, the size of a scrollbar but twice as wide, sliding in from the
// edge exactly like the notification cards.
//
// Volume and brightness draw a white fill from the bottom of a dark track.
// Colour temperature instead colours the whole track warm at the bottom and
// cool at the top, with a wider white marker riding it.
//
// Values arrive over IPC from apps/niri/osd.nix, which reads them after the
// keybind has already changed the device. The QML stays hardware-agnostic.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: root

    // Kept true for the whole fade-out, because unmapping the window would
    // kill the animation. hide() flips it back after the pill is gone.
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

    readonly property int trackWidth: 26
    readonly property int trackHeight: 200
    // Room for the temperature marker to overhang the track without being
    // clipped by the surface.
    readonly property int surfaceWidth: 54

    implicitWidth: root.surfaceWidth
    implicitHeight: root.trackHeight
    visible: root.open
    color: "transparent"
    anchors {
        top: true
        right: true
    }
    margins {
        top: root.screen ? Math.round((root.screen.height - root.trackHeight) / 2) : 300
        right: 0
    }
    exclusionMode: ExclusionMode.Ignore
    focusable: false
    // Visual only. The empty input region keeps clicks going to whatever sits
    // underneath while the bar is on screen.
    mask: Region {}

    WlrLayershell.namespace: "osd"
    WlrLayershell.layer: WlrLayer.Overlay

    function show(kind, value, muted) {
        root.kind = kind
        root.value = value
        root.muted = muted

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
        height: root.trackHeight

        // Level: dark groove with a white fill rising from the bottom.
        Rectangle {
            id: track
            anchors.centerIn: parent
            width: root.trackWidth
            height: root.trackHeight
            radius: root.trackWidth / 2
            visible: !root.temperature
            color: "#32302f"

            Rectangle {
                anchors {
                    left: parent.left
                    right: parent.right
                    bottom: parent.bottom
                }
                height: Math.max(root.fraction * track.height, root.fraction > 0 ? track.width : 0)
                radius: root.trackWidth / 2
                color: "#ffffff"
                opacity: root.muted ? 0.35 : 1

                Behavior on height {
                    NumberAnimation { duration: 90; easing.type: Easing.OutCubic }
                }
            }
        }

        // Temperature: the track itself is the scale, warm at the bottom and
        // cool at the top, with a white line wider than the track riding it.
        Rectangle {
            id: scale
            anchors.centerIn: parent
            width: root.trackWidth
            height: root.trackHeight
            radius: root.trackWidth / 2
            visible: root.temperature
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
                NumberAnimation { duration: 90; easing.type: Easing.OutCubic }
            }
        }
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

    IpcHandler {
        target: "osd"

        function volume(pct: string, muted: string): string {
            root.show("volume", Number(pct), muted === "true")
            return "ok"
        }

        function brightness(pct: string): string {
            root.show("brightness", Number(pct), false)
            return "ok"
        }

        function screenpad(pct: string): string {
            root.show("screenpad", Number(pct), false)
            return "ok"
        }

        function temperature(kelvin: string): string {
            root.show("temperature", Number(kelvin), false)
            return "ok"
        }
    }
}

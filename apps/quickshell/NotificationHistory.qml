// Notification history, opened by Mod+N through
// `quickshell ipc call notifications toggle`.
//
// Same shape as VocabPanel: a dimmed desktop, a centered card, Esc to close.
// The model is owned by NotificationCenter and passed in, so this file only
// renders and reports the two actions back.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Notifications
import Quickshell.Wayland

PanelWindow {
    id: root

    property var entries: null
    property bool open: false

    signal clearAllRequested()
    signal removeRequested(int key)

    function show() {
        root.open = true
    }

    function hide() {
        root.open = false
    }

    function toggle(): string {
        root.open = !root.open
        return root.open ? "open" : "closed"
    }

    function formatTime(ms): string {
        const then = new Date(ms)
        const now = new Date()
        if (then.toDateString() === now.toDateString())
            return Qt.formatDateTime(then, "HH:mm")
        return Qt.formatDateTime(then, "MMM d HH:mm")
    }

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

    WlrLayershell.namespace: "notifications-history"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive
                                           : WlrKeyboardFocus.None

    onOpenChanged: {
        if (root.open)
            Qt.callLater(function() { card.forceActiveFocus() })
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
                spacing: 10

                Text {
                    Layout.fillWidth: true
                    text: "Notifications"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 20
                    font.bold: true
                    color: "#ebdbb2"
                }

                Rectangle {
                    id: clearButton
                    implicitWidth: clearLabel.implicitWidth + 24
                    implicitHeight: 30
                    radius: 8
                    color: clearHover.containsMouse ? "#3c3836" : "#282828"
                    border.width: 1
                    border.color: clearHover.containsMouse ? "#ea6962" : "#504945"

                    Text {
                        id: clearLabel
                        anchors.centerIn: parent
                        text: "Clear all"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 12
                        color: clearHover.containsMouse ? "#ea6962" : "#d4be98"
                    }

                    MouseArea {
                        id: clearHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.clearAllRequested()
                    }
                }

                Text {
                    text: "Esc"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 12
                    color: "#a89984"
                }
            }

            RowLayout {
                Layout.fillWidth: true

                Text {
                    Layout.fillWidth: true
                    text: (root.entries ? root.entries.count : 0) + " kept. Newest first; x drops one."
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 12
                    color: "#a89984"
                }
            }

            ListView {
                id: list
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 2
                model: root.entries

                delegate: Rectangle {
                    required property int key
                    required property string app
                    required property string summary
                    required property string body
                    required property string icon
                    required property int urgency
                    required property real time

                    width: list.width
                    height: 78
                    radius: 8
                    color: rowHover.containsMouse ? "#32302f" : "transparent"

                    Item {
                        id: avatar
                        anchors {
                            left: parent.left
                            leftMargin: 10
                            top: parent.top
                            topMargin: 12
                        }
                        width: 30
                        height: 30

                        Rectangle {
                            anchors.fill: parent
                            radius: 8
                            color: "#282828"
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: iconImage.status !== Image.Ready
                            text: app.length > 0 ? app.charAt(0).toUpperCase() : "?"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 15
                            font.bold: true
                            color: "#e78a4e"
                        }

                        Image {
                            id: iconImage
                            anchors.fill: parent
                            anchors.margins: 4
                            source: {
                                if (!icon)
                                    return ""
                                if (icon.charAt(0) === "/")
                                    return "file://" + icon
                                return Quickshell.iconPath(icon, true)
                            }
                            fillMode: Image.PreserveAspectFit
                            sourceSize.width: 40
                            sourceSize.height: 40
                        }
                    }

                    Column {
                        anchors {
                            left: avatar.right
                            leftMargin: 10
                            right: removeMark.left
                            rightMargin: 10
                            top: parent.top
                            topMargin: 10
                        }
                        spacing: 2

                        Item {
                            width: parent.width
                            height: 14

                            Text {
                                id: appLabel
                                anchors {
                                    left: parent.left
                                    right: timeLabel.left
                                    rightMargin: 8
                                    verticalCenter: parent.verticalCenter
                                }
                                text: app.toUpperCase()
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 10
                                font.letterSpacing: 1
                                color: urgency === NotificationUrgency.Critical ? "#ea6962" : "#e78a4e"
                                elide: Text.ElideRight
                            }

                            Text {
                                id: timeLabel
                                anchors {
                                    right: parent.right
                                    verticalCenter: parent.verticalCenter
                                }
                                horizontalAlignment: Text.AlignRight
                                text: root.formatTime(time)
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 10
                                color: "#665c54"
                            }
                        }

                        Text {
                            width: parent.width
                            text: summary
                            textFormat: Text.PlainText
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 14
                            font.bold: true
                            color: "#ebdbb2"
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: body
                            textFormat: Text.PlainText
                            visible: text.length > 0
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 12
                            color: "#a89984"
                            lineHeight: 1.15
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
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
                        color: rowHover.containsMouse ? "#ea6962" : "#7c6f64"

                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -6
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.removeRequested(key)
                        }
                    }

                    MouseArea {
                        id: rowHover
                        anchors.fill: parent
                        hoverEnabled: true
                        z: -1
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: !root.entries || root.entries.count === 0
                    text: "Nothing yet. New notifications land here as they arrive."
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 13
                    color: "#7c6f64"
                }
            }
        }
    }
}

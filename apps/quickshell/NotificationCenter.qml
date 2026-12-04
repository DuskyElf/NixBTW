// Desktop notifications: the org.freedesktop.Notifications daemon, the stack
// that slides in from the right edge, and the history window behind
// `quickshell ipc call notifications toggle` (Mod+N).
//
// This replaces mako, so Quickshell is the only notification daemon. A
// notification is tracked the moment it arrives: tracked is what keeps the
// object alive, and the popup reads its fields live so a client that replaces
// its bubble updates the text in place.
//
// The server destroys the object on expire(), so history stores plain copies
// of the fields taken on arrival. A progress-style readout that sets its own
// sub-second timeout is left out of history: it is a live indicator, not a
// message.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Wayland

Scope {
    id: root

    // Five seconds unless the client asked for something else. -1 is the
    // spec's "server default" and 0 means "no timeout"; both fall back here.
    readonly property int defaultTimeoutMs: 5000
    readonly property int maxHistory: 200
    readonly property int popupWidth: 380
    readonly property int popupHeight: 108
    readonly property int peekHeight: 44
    readonly property int summaryHeight: 36
    readonly property int edgeMargin: 16

    // Newest first. The popup stack keeps live Notification objects so a
    // replaced bubble updates in place; history keeps strings only.
    ListModel { id: popups }
    ListModel { id: history }

    // Only the newest notification gets a full card. The next one tucks under
    // it as a single row, and the rest collapse into one summary line.
    property var shownNote: null
    property int shownKey: -1
    property var secondNote: null
    property int hiddenCount: 0
    property string summaryLabel: ""
    property bool topHovered: false
    property bool armed: true
    property bool closing: false
    property int closingKey: -1
    property bool closingExpired: true
    property bool bulk: false

    // Height follows the stack down, but shrinking waits for the slide-out
    // animation so the last card is not clipped mid-fade.
    property real shownHeight: 0

    NotificationServer {
        id: server
        keepOnReload: true
        // Advertised so clients attach their default action, which is what a
        // left click runs. Mako advertised it too.
        actionsSupported: true
        onNotification: (notification) => root.ingest(notification)
    }

    Connections {
        target: popups
        function onCountChanged() { root.refreshStack() }
    }

    function ingest(note) {
        // Must happen inside the signal handler: the server deletes a
        // notification that nobody tracked when the handler returns.
        note.tracked = true

        const copy = {
            key: note.id,
            app: note.appName || "Notification",
            summary: note.summary || "",
            body: note.body || "",
            icon: note.appIcon || "",
            urgency: note.urgency,
            time: Date.now()
        }

        // A reload re-emits the cards that were still on screen. Adopt them
        // into the stack so they can expire, but not into history: the
        // history is scoped to this component, and a partial list of
        // survivors is worse than an empty one.
        if (!note.lastGeneration && !note.transient && !root.isLiveReadout(note)) {
            for (let i = 0; i < history.count; ++i) {
                if (history.get(i).key === copy.key) {
                    history.remove(i)
                    break
                }
            }
            history.insert(0, copy)
            while (history.count > maxHistory)
                history.remove(history.count - 1)
        }

        popups.insert(0, { key: note.id, note: note })
        note.closed.connect(function() { root.forget(note) })
        // A replace updates the same object without re-emitting the
        // notification signal, so restart the countdown here. This is what
        // keeps a held key from expiring mid-repeat.
        note.summaryChanged.connect(function() { root.rearm(note) })
        note.bodyChanged.connect(function() { root.rearm(note) })
        note.expireTimeoutChanged.connect(function() { root.rearm(note) })
    }

    // A sub-second timeout marks a live indicator, not a message.
    function isLiveReadout(note): bool {
        return note.expireTimeout > 0 && note.expireTimeout <= 1000
    }

    // Restart the top card's countdown without breaking the timer's binding.
    function rearm(note) {
        if (note !== root.shownNote)
            return
        root.armed = false
        Qt.callLater(function() { root.armed = true })
    }

    function timeoutFor(note): int {
        if (!note)
            return 0
        if (note.expireTimeout > 0)
            return note.expireTimeout
        return root.defaultTimeoutMs
    }

    // The history window, opened by Mod+N. It owns its own open state so the
    // bind only has to call toggle().
    NotificationHistory {
        id: historyPanel
        entries: history
        onClearAllRequested: root.clearAll()
        onRemoveRequested: (key) => root.removeEntry(key)
    }

    PanelWindow {
        id: popupWindow
        anchors {
            top: true
            right: true
        }
        margins {
            top: root.edgeMargin
            right: root.edgeMargin
        }
        implicitWidth: root.popupWidth
        // The window has to stay mapped: Quickshell does not create the
        // content item of an invisible window, so the stack would never report
        // a height and could never become visible. One pixel of transparent
        // surface is the price. The history window covers the stack by
        // clipping it here instead of unmapping.
        implicitHeight: Math.max(1, historyPanel.open ? 1 : root.shownHeight)
        visible: true
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        focusable: false

        WlrLayershell.namespace: "notifications-popups"
        WlrLayershell.layer: WlrLayer.Overlay

        Item {
            id: stack
            anchors {
                top: parent.top
                right: parent.right
            }
            width: popupWindow.width
            implicitHeight: root.stackHeight()

            // Older notifications show as a single tucked row under the top
            // card. The card overlaps its first 14px, so only the row peeks.
            Rectangle {
                id: peek
                x: 0
                y: root.popupHeight - 14
                width: root.popupWidth
                height: root.peekHeight
                radius: 10
                color: "#242424"
                border.width: 1
                border.color: "#3c3836"
                visible: root.secondNote !== null

                Row {
                    anchors {
                        left: parent.left
                        right: parent.right
                        bottom: parent.bottom
                        leftMargin: 14
                        rightMargin: 14
                        bottomMargin: 8
                    }
                    height: 20
                    spacing: 8

                    Rectangle {
                        width: 20
                        height: 20
                        radius: 6
                        color: "#2f2f2f"

                        Text {
                            anchors.centerIn: parent
                            text: root.secondNote ? (root.secondNote.appName || "?").charAt(0).toUpperCase() : ""
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 11
                            font.bold: true
                            color: "#e78a4e"
                        }
                    }

                    Text {
                        width: parent.width - 28
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.secondNote ? ((root.secondNote.appName ? root.secondNote.appName.toUpperCase() + "  " : "") + root.secondNote.summary) : ""
                        textFormat: Text.PlainText
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 12
                        color: "#a89984"
                        elide: Text.ElideRight
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: historyPanel.show()
                }
            }

            Rectangle {
                id: summaryRow
                x: 0
                y: root.popupHeight - 14 + root.peekHeight + 6
                width: root.popupWidth
                height: root.summaryHeight
                radius: 10
                color: summaryHover.containsMouse ? "#32302f" : "#282828"
                border.width: 1
                border.color: summaryHover.containsMouse ? "#e78a4e" : "#3c3836"
                visible: root.hiddenCount > 0

                Text {
                    anchors.centerIn: parent
                    width: parent.width - 24
                    horizontalAlignment: Text.AlignHCenter
                    text: root.summaryLabel
                    textFormat: Text.PlainText
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 12
                    color: summaryHover.containsMouse ? "#d4be98" : "#a89984"
                    elide: Text.ElideRight
                }

                MouseArea {
                    id: summaryHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: historyPanel.show()
                }
            }

            Rectangle {
                id: topCard
                x: 0
                width: root.popupWidth
                height: root.popupHeight
                radius: 10
                opacity: 1
                color: "#1d2021"
                border.width: 1
                border.color: root.shownNote && root.shownNote.urgency === NotificationUrgency.Critical ? "#ea6962" : "#e78a4e"
                visible: root.shownNote !== null

                MouseArea {
                    id: topHover
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.topHovered = true
                    onExited: root.topHovered = false
                    onClicked: (event) => {
                        if (event.button === Qt.RightButton)
                            root.closeTop(false)
                        else
                            root.activateTop()
                    }
                }

                Item {
                    id: avatar
                    anchors {
                        left: parent.left
                        top: parent.top
                        margins: 14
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
                        text: root.shownNote ? (root.shownNote.appName || "?").charAt(0).toUpperCase() : "?"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 15
                        font.bold: true
                        color: "#e78a4e"
                    }

                    Image {
                        id: iconImage
                        anchors.fill: parent
                        anchors.margins: 4
                        source: root.shownNote ? root.iconSource(root.shownNote.appIcon) : ""
                        fillMode: Image.PreserveAspectFit
                        sourceSize.width: 40
                        sourceSize.height: 40
                    }
                }

                Column {
                    anchors {
                        left: avatar.right
                        leftMargin: 10
                        right: parent.right
                        rightMargin: 14
                        top: parent.top
                        topMargin: 13
                    }
                    spacing: 3

                    Text {
                        width: parent.width
                        text: root.shownNote ? (root.shownNote.appName || "Notification").toUpperCase() : ""
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 10
                        font.letterSpacing: 1
                        color: root.shownNote && root.shownNote.urgency === NotificationUrgency.Critical ? "#ea6962" : "#e78a4e"
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        text: root.shownNote ? root.shownNote.summary : ""
                        textFormat: Text.PlainText
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 14
                        font.bold: true
                        color: "#ebdbb2"
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        text: root.shownNote ? root.shownNote.body : ""
                        textFormat: Text.PlainText
                        visible: text.length > 0
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 12
                        color: "#d4be98"
                        lineHeight: 1.15
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }
            }
        }

        Connections {
            target: stack
            function onImplicitHeightChanged() { root.syncHeight() }
        }

        Timer {
            id: shrinkTimer
            interval: 280
            onTriggered: root.shownHeight = stack.implicitHeight
        }
    }

    function stackHeight(): real {
        if (root.shownNote === null)
            return 0
        if (root.secondNote === null)
            return root.popupHeight
        if (root.hiddenCount > 0)
            return root.popupHeight - 14 + root.peekHeight + 6 + root.summaryHeight
        return root.popupHeight - 14 + root.peekHeight
    }

    function summaryFor(count): string {
        let apps = []
        for (let i = 2; i < count; ++i) {
            const note = popups.get(i).note
            const app = note && note.appName ? note.appName : ""
            if (app && apps.indexOf(app) < 0)
                apps.push(app)
        }
        const hidden = root.hiddenCount
        if (apps.length === 0)
            return hidden + " more"
        if (apps.length === 1)
            return hidden + " more from " + apps[0]
        if (apps.length === 2)
            return hidden + " more from " + apps[0] + " and " + apps[1]
        let list = apps.slice(0, 2).join(", ") + ", and " + apps[2]
        if (apps.length > 3)
            list += "\u2026"
        return hidden + " more from " + list
    }

    function refreshStack() {
        if (root.closing || root.bulk)
            return
        const previousKey = root.shownKey
        const count = popups.count
        root.shownNote = count > 0 ? popups.get(0).note : null
        root.shownKey = count > 0 ? popups.get(0).key : -1
        root.secondNote = count > 1 ? popups.get(1).note : null
        root.hiddenCount = Math.max(0, count - 2)
        root.summaryLabel = root.hiddenCount > 0 ? root.summaryFor(count) : ""

        if (root.shownKey !== previousKey) {
            root.rearm(root.shownNote)
            if (root.shownKey >= 0 && topCard) {
                topCard.opacity = 1
                topCard.x = root.popupWidth
                slideIn.restart()
            }
        }
    }

    function syncHeight() {
        if (!stack)
            return
        if (stack.implicitHeight === 0) {
            // Nothing left to clip, so drop the input surface immediately
            // instead of waiting out the shrink delay.
            shrinkTimer.stop()
            root.shownHeight = 0
        } else if (stack.implicitHeight > root.shownHeight) {
            root.shownHeight = stack.implicitHeight
        } else {
            shrinkTimer.restart()
        }
    }

    // The top card times out after the client's timeout, or five seconds.
    // Hover pauses it; leaving restarts the full countdown rather than
    // resuming a fraction. Hidden notifications wait their turn in the stack.
    Timer {
        id: topExpiry
        interval: root.shownNote ? root.timeoutFor(root.shownNote) : 0
        running: root.shownNote !== null && root.armed && !root.topHovered && !root.closing
        onTriggered: root.closeTop(true)
    }

    // Slide in from the right edge. The card starts outside the surface, so
    // the compositor clips it until it crosses the edge.
    NumberAnimation {
        id: slideIn
        target: topCard
        property: "x"
        from: root.popupWidth
        to: 0
        duration: 260
        easing.type: Easing.OutCubic
    }

    // Fade right on the way out. The record is removed only after the card is
    // gone, so its text stays put while it moves.
    ParallelAnimation {
        id: fadeOut
        NumberAnimation {
            target: topCard
            property: "x"
            to: root.popupWidth
            duration: 220
            easing.type: Easing.InCubic
        }
        NumberAnimation {
            target: topCard
            property: "opacity"
            to: 0
            duration: 200
        }
        onFinished: {
            const key = root.closingKey
            root.closingKey = -1
            root.closing = false
            if (key >= 0)
                root.closeKey(key, root.closingExpired)
            root.refreshStack()
        }
    }

    function closeTop(expired) {
        if (root.closing || root.shownNote === null)
            return
        root.closing = true
        root.closingKey = root.shownKey
        root.closingExpired = expired
        fadeOut.restart()
    }

    // Left click runs the client's default action, as mako does, then jumps
    // to the app. Quickshell's invoke() only emits ActionInvoked with no
    // xdg-activation token (mako mints one from the click), so without the
    // explicit focus the target opens in the background under niri.
    // The click always dismisses its own card, even when no default action
    // exists. invoke() already closes non-resident notifications itself; the
    // closeKey on the captured key is then a harmless no-op, and the card
    // that slid up behind it is left alone.
    function activateTop() {
        if (!root.shownNote || root.closing)
            return
        const note = root.shownNote
        const key = root.shownKey
        const entry = note.desktopEntry || ""
        const app = note.appName || ""
        let invoked = false
        const actions = note.actions
        for (let i = 0; i < actions.length; ++i) {
            if (actions[i].identifier === "default") {
                actions[i].invoke()
                invoked = true
                break
            }
        }
        // Only jump when the click ran something: a plain dismiss click on
        // an FYI notification stays a dismiss, as mako does.
        if (invoked)
            root.focusApp(entry, app)
        if (key === root.shownKey)
            root.closeTop(false)
        else
            root.closeKey(key, false)
    }

    // Ask niri to focus the notification's app. Urgent first: a link that
    // re-targets an existing window (browser on another workspace) shows up
    // as urgent, even when it is not the sender. Then the sender itself.
    // exec() restarts the helper when clicks come back to back; assigning
    // command + running would drop the second one while the first sleeps.
    function focusApp(entry, app) {
        focusRunner.exec(["sh", "-c", "exec \"$HOME\"/.config/quickshell/focus-notify.sh \"$1\" \"$2\"", "quickshell-notify-focus", entry, app])
    }

    Process {
        id: focusRunner
        command: ["true"]
    }

    // The Notification object has to stay alive while the remove transition
    // runs, so expire/dismiss waits for the card to finish sliding out.
    property var pendingClose: []

    function later(note, expired) {
        root.pendingClose = root.pendingClose.concat([ { note: note, expired: expired } ])
        sweep.restart()
    }

    Timer {
        id: sweep
        interval: 320
        onTriggered: {
            const list = root.pendingClose
            root.pendingClose = []
            for (let i = 0; i < list.length; ++i) {
                const item = list[i]
                if (!item.note)
                    continue
                if (item.expired)
                    item.note.expire()
                else
                    item.note.dismiss()
            }
        }
    }

    // The client closed it itself (a withdrawn or replaced notification).
    // Nothing to expire, just drop the card.
    function forget(note) {
        for (let i = 0; i < popups.count; ++i) {
            if (popups.get(i).note === note) {
                popups.remove(i)
                return
            }
        }
    }

    // Remove by key. `expired` tells the client whether the timeout or the
    // user ended it.
    function closeKey(key, expired): bool {
        for (let i = 0; i < popups.count; ++i) {
            if (popups.get(i).key !== key)
                continue
            const note = popups.get(i).note
            popups.remove(i)
            if (note)
                root.later(note, expired)
            return true
        }
        return false
    }

    function removeEntry(key) {
        for (let i = 0; i < history.count; ++i) {
            if (history.get(i).key === key) {
                history.remove(i)
                break
            }
        }
        if (key === root.shownKey)
            root.closeTop(false)
        else
            root.closeKey(key, false)
    }

    function clearAll(): string {
        root.bulk = true
        while (popups.count > 0) {
            const note = popups.get(0).note
            popups.remove(0)
            if (note)
                root.later(note, true)
        }
        history.clear()
        root.bulk = false
        root.refreshStack()
        return "cleared"
    }

    // Used by the break-timer bind: `quickshell ipc call notifications dismiss ID`.
    function dismissId(id): string {
        const key = Number(id)
        if (isNaN(key))
            return "invalid"
        if (key === root.shownKey) {
            root.closeTop(false)
            return "dismissed"
        }
        return root.closeKey(key, false) ? "dismissed" : "missing"
    }

    function iconSource(icon): string {
        if (!icon)
            return ""
        if (icon.charAt(0) === "/")
            return "file://" + icon
        return Quickshell.iconPath(icon, true)
    }

    IpcHandler {
        target: "notifications"
        function toggle(): string { return historyPanel.toggle() }
        function dismiss(id: string): string { return root.dismissId(id) }
        function activate(): string { root.activateTop(); return "ok" }
        function clear(): string { return root.clearAll() }
    }
}

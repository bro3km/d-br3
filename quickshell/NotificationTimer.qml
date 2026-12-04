import QtQuick
import Quickshell.Services.Notifications

// Timeout of one notification (Notifications.qml): expireTimeout (ms), else 5 s (low 3 s). Critical
// ones and expireTimeout 0 stay until closed. Paused while hovered, the rest of the time continues.
Timer {
    id: root

    required property var modelData
    property bool paused: false

    // Total time in ms, 0 = never
    readonly property int total: {
        const n = modelData;
        if (n.urgency === NotificationUrgency.Critical || n.expireTimeout === 0)
            return 0;
        if (n.expireTimeout > 0)
            return n.expireTimeout;
        return n.urgency === NotificationUrgency.Low ? 3000 : 5000;
    }
    property real remaining: total
    property real startedAt: 0

    onTotalChanged: remaining = total

    // A replace (replaces_id) updates the same object: start the full time again. Only seen
    // when something visible changes.
    readonly property string content: modelData.summary + "\n" + modelData.body + "\n" + modelData.appIcon
    onContentChanged: {
        remaining = total;
        if (running) {
            startedAt = Date.now();
            restart();
        }
    }
    interval: Math.max(1, remaining)
    running: total > 0 && !paused

    onRunningChanged: {
        if (running)
            startedAt = Date.now();
        else if (startedAt > 0)
            remaining = Math.max(50, remaining - (Date.now() - startedAt));
    }
    // Already running at creation: onRunningChanged does not fire then
    Component.onCompleted: if (running) startedAt = Date.now()
    // Emitted just before the notification is closed (Notifications.qml keeps a copy)
    signal expiring()
    onTriggered: {
        expiring();
        modelData.expire();
    }
}

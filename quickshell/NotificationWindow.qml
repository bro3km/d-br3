pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Notification pill on one screen, directly under the bar, only on the focused screen.
// Collapsed: NotificationPill. Opened (hover or click): up to 4 NotificationCards, newest on
// top. The layer surface never changes size: it is always as large as the opened state
// (transparent), input is limited to the box; blur comes from a separate surface below. No
// shadow (design language).
PanelWindow {
    id: win

    required property var service
    // Constant output name; reading screen.name inside shown loops, as the window reports
    // its screen again when it becomes visible
    required property string outputName

    // Only on the focused screen (niri focuses the screen the mouse is on)
    readonly property bool shown: service.count > 0
        && (Niri.focusedOutput === "" || outputName === Niri.focusedOutput)
    // Opened by a click; closes when the mouse leaves
    property bool pinned: false
    // A reply is being typed
    property bool editing: false
    // Opened by hovering the pill (any number of notifications); stays open while the pointer
    // stays inside, also when more arrive. Cleared by leaveCheck.
    property bool hoverOpen: false
    readonly property bool expanded: shown && (pinned || editing || hoverOpen)
    // Moment of the last opening (click or hover): cards ignore clicks right after it
    property real openedAt: 0
    onExpandedChanged: if (expanded) openedAt = Date.now()

    // Fixed surface: opened width and maximum height
    // 85 % of the former 440 x 720, the width rounded to a multiple of 8 (see below)
    readonly property int boxWidth: Math.round(Theme.ps(440) / 8) * 8
    readonly property int maxHeight: Theme.ps(720)

    // Rounded up so box and blur surface both sit on whole physical pixels (scale 1.25):
    // width multiple of 8 (centered offsets are multiples of 4), height multiple of 4
    readonly property real targetWidth: expanded ? boxWidth : Math.ceil(pill.implicitWidth / 8) * 8
    readonly property real targetHeight: Math.ceil((expanded ? Math.min(list.implicitHeight, maxHeight) : pill.implicitHeight) / 4) * 4

    // Blur surface: a separate input-less layer surface below this one (a resizing input
    // surface made the hover flicker), niri's layer-rule gives it blur and round corners.
    // It changes size only after a configure round trip, and until its new buffer arrives niri
    // draws the old one at the new position. So box and blur take turns, and the blur never
    // reaches past the box in any frame:
    // - the box grows first, the blur follows once the box is on screen;
    // - the blur shrinks first, at the left edge of the box (where its old buffer stays inside
    //   the box), then moves to its place; the box follows once the blur is on screen there.
    // While the box fades (in or out) the blur is 1px behind it, as a translucent box would
    // show the blur around its content. All x values relative to this surface.
    readonly property int center: boxWidth / 2
    // Left edge of this surface as niri centers it
    readonly property int surfaceX: Math.floor((screen.width - boxWidth) / 2)
    // Box as on screen in the last frame of this surface (1px while it is translucent)
    property real boxShownWidth: 1
    property real boxShownHeight: 1
    // Box as synced into the frame being rendered: frameSwapped arrives later (queued from the
    // render thread), when the box may already have changed again
    property real boxFrameWidth: 1
    property real boxFrameHeight: 1
    // Blur surface as on screen in its last frame
    property real bgShownX: center
    property real bgShownWidth: 1
    property real bgShownHeight: 1
    // The blur surface has drawn a frame since it was mapped; this surface maps only then,
    // as niri stacks the surface mapped last on top
    property bool bgReady: false

    // Box: the target, but never smaller than the blur on screen
    readonly property real boxNowWidth: Math.max(targetWidth, 2 * (center - bgShownX), 2 * (bgShownX + bgShownWidth - center))
    readonly property real boxNowHeight: Math.max(targetHeight, bgShownHeight)
    // Opaque while shown and until the blur has shrunk away behind it
    readonly property bool boxSolid: (shown && bgReady) || bgShownWidth > 1 || bgShownHeight > 1

    // Blur surface: the target (1px while the box is not shown), within the box on screen
    readonly property real bgTargetWidth: shown ? targetWidth : 1
    readonly property real bgTargetHeight: shown ? targetHeight : 1
    readonly property real bgWidth: Math.min(bgTargetWidth, boxShownWidth)
    readonly property real bgHeight: Math.min(bgTargetHeight, boxShownHeight)
    readonly property real bgX: Math.floor(Math.max(center - boxShownWidth / 2,
        Math.min(center - bgTargetWidth / 2, center + boxShownWidth / 2 - Math.max(bgShownWidth, bgWidth))))

    // Waiting for a blur frame that may never come (output off, no frame callback): the
    // first one after mapping, the shrink before the box hides, or the shrink before the
    // box follows. bgWatchdog then assumes it came: at worst a short blur rest, never an
    // invisible or click-catching box.
    readonly property bool bgWaiting: (bg.visible && !bgReady)
        || (!shown && (bgShownWidth > 1 || bgShownHeight > 1))
        || (shown && (boxNowWidth > targetWidth || boxNowHeight > targetHeight))

    function updateEditing() {
        let e = false;
        for (let i = 0; i < cards.count; i++)
            e = e || ((cards.itemAt(i) as NotificationCard)?.editing ?? false);
        editing = e;
    }

    anchors.top: true
    margins.top: service.pillTop
    implicitWidth: boxWidth
    implicitHeight: maxHeight
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    // Clicks outside the box go through
    mask: Region { item: box; radius: Theme.radius }
    visible: bgReady
    WlrLayershell.layer: WlrLayer.Overlay
    // Keyboard only when the reply field is clicked
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    // Own namespace for niri's layer-rule (corner radius)
    WlrLayershell.namespace: "quickshell-notifications"

    Connections {
        target: box.Window.window
        // Last point on the GUI thread before the scene graph syncs
        function onAfterAnimating() {
            const solid = box.opacity === 1;
            win.boxFrameWidth = solid ? box.width : 1;
            win.boxFrameHeight = solid ? box.height : 1;
        }
        function onFrameSwapped() {
            win.boxShownWidth = win.boxFrameWidth;
            win.boxShownHeight = win.boxFrameHeight;
        }
    }

    PanelWindow {
        id: bg

        screen: win.screen
        anchors.top: true
        anchors.left: true
        margins.top: win.service.pillTop
        margins.left: left
        implicitWidth: win.bgWidth
        implicitHeight: win.bgHeight
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        mask: Region {}
        visible: win.shown || box.opacity > 0
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell-notifications-bg"

        readonly property int left: win.surfaceX + win.bgX
        // Extent (x relative to win) that may be on screen with the frame being rendered: as
        // synced, widened by every change until frameSwapped, as a resize after the sync may
        // still reach niri with this frame. Too large only delays the box shrinking.
        property real frameLeft: win.center
        property real frameRight: win.center
        property real frameHeight: 1

        function track(reset: bool) {
            const l = left - win.surfaceX;
            const r = l + Math.max(width, implicitWidth);
            const h = Math.max(height, implicitHeight);
            frameLeft = reset ? l : Math.min(frameLeft, l);
            frameRight = reset ? r : Math.max(frameRight, r);
            frameHeight = reset ? h : Math.max(frameHeight, h);
        }

        // A new size or position reaches niri only with a frame, and an idle surface may wait
        // up to a second for one (update() alone did not help). A short animation makes it
        // draw frames at once; it draws nothing itself.
        onLeftChanged: {
            track(false);
            bgKick.restart();
        }
        onImplicitWidthChanged: {
            track(false);
            bgKick.restart();
        }
        onImplicitHeightChanged: {
            track(false);
            bgKick.restart();
        }
        onVisibleChanged: if (!visible) {
            win.bgReady = false;
            win.bgShownX = win.center;
            win.bgShownWidth = 1;
            win.bgShownHeight = 1;
        }

        Item {
            id: bgFrame

            NumberAnimation on x {
                id: bgKick
                from: 0
                to: 1
                duration: 200
                running: false
            }
        }

        Connections {
            target: bgFrame.Window.window
            function onAfterAnimating() {
                bg.track(true);
            }
            function onFrameSwapped() {
                if (!bg.visible)
                    return;
                win.bgShownX = bg.frameLeft;
                win.bgShownWidth = bg.frameRight - bg.frameLeft;
                win.bgShownHeight = bg.frameHeight;
                win.bgReady = true;
            }
        }
    }

    Timer {
        id: bgWatchdog
        interval: 500
        // Tries again while still waiting
        repeat: true
        running: win.bgWaiting
        onTriggered: {
            win.bgShownWidth = win.bgWidth;
            win.bgShownHeight = win.bgHeight;
            win.bgShownX = win.bgX;
            win.bgReady = true;
        }
    }

    onEditingChanged: if (!editing && !hover.hovered) pinned = false
    onShownChanged: if (!shown) {
        pinned = false;
        hoverOpen = false;
    }

    // Timers stay paused while the pill is opened, hovered or not
    Binding {
        target: win.service
        property: "hovered"
        value: hover.hovered || win.expanded
        when: win.shown
    }

    // Pointer lost during the rebuild: close (click or hover opened) only if it is still
    // outside afterwards
    Timer {
        id: leaveCheck
        interval: 120
        onTriggered: if (!hover.hovered) {
            win.hoverOpen = false;
            if (!win.editing)
                win.pinned = false;
        }
    }

    Rectangle {
        id: box
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        width: win.boxNowWidth
        height: win.boxNowHeight
        clip: true
        // Same radius as the kitty windows
        radius: Theme.radius
        // Black like kitty (background_opacity 0.85)
        color: Qt.rgba(0, 0, 0, 0.85)

        opacity: win.boxSolid ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        HoverHandler {
            id: hover
            onHoveredChanged: {
                if (hovered) {
                    leaveCheck.stop();
                    if (win.shown)
                        win.hoverOpen = true;
                } else {
                    leaveCheck.restart();
                }
            }
        }

        NotificationPill {
            id: pill
            anchors.centerIn: parent
            visible: !win.expanded
            head: win.service.head
            count: win.service.count
            onClicked: button => {
                if (button === Qt.RightButton)
                    win.service.items.forEach(n => n.dismiss());
                else
                {
                    // Stamp before the cards appear under the pointer
                    win.openedAt = Date.now();
                    win.pinned = true;
                }
            }
        }

        // Scrolls when the cards are taller than the maximum height
        Flickable {
            id: flick
            visible: win.expanded
            anchors.fill: parent
            contentWidth: width
            contentHeight: list.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            GridLayout {
                id: list
                width: flick.width
                columns: 1
                rowSpacing: 0

                // Newest on top, the 4 newest are shown
                Repeater {
                    id: cards
                    model: win.service.server.trackedNotifications
                    onItemRemoved: Qt.callLater(win.updateEditing)

                    NotificationCard {
                        required property var modelData
                        notif: modelData
                        service: win.service
                        openedAt: win.openedAt
                        // Position among the notifications that may pop up (-1 = silenced)
                        readonly property int rank: win.service.items.indexOf(modelData)
                        divider: Layout.row > 0
                        visible: rank >= 0 && rank >= win.service.count - 4
                        Layout.fillWidth: true
                        Layout.row: win.service.count - 1 - rank
                        onEditingChanged: win.updateEditing()
                    }
                }
            }
        }
    }
}

import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

// Wallpaper picker (from br3-dots): grid of all wallpapers, click or Enter sets one.
// Toggle: qs ipc call wallpapers toggle   (Super+Shift+T)
Scope {
    id: root

    property bool open: false

    IpcHandler {
        target: "wallpapers"
        function toggle(): void { root.open = !root.open }
        function open(): void { root.open = true }
        function close(): void { root.open = false }
    }

    LazyLoader {
        id: loader

        // Stays loaded until the fold-back animation has ended (Reveal)
        property bool keep: false

        active: root.open || keep

        PanelWindow {
            id: win

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            // The dimming fades with the unfold
            color: Qt.rgba(0, 0, 0, 0.35 * reveal.progress)
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-wallpapers"

            // Click outside the card closes
            MouseArea {
                anchors.fill: parent
                onClicked: root.open = false
            }

            // Centred by its full size, so the top edge stays put while it unfolds
            Reveal {
                id: reveal
                x: (win.width - fullWidth) / 2
                y: (win.height - fullHeight) / 2
                open: root.open
                onAliveChanged: loader.keep = alive
            }

            Rectangle {
                id: card
                parent: reveal.holder
                width: Math.min(win.width - Theme.ps(80), Theme.ps(960))
                height: Math.min(win.height - Theme.ps(120), Theme.ps(620))
                radius: Theme.radius
                color: Theme.surface

                // Swallow clicks so they don't close the picker
                MouseArea { anchors.fill: parent }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.ps(20)
                    spacing: Theme.ps(14)

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.ps(10)

                        LineIcon { name: "image"; color: Theme.accent; size: Theme.ps(20); anchors.verticalCenter: undefined }
                        Label { text: "Wallpaper"; font.pixelSize: 14; font.weight: Font.Bold; anchors.verticalCenter: undefined }
                        Label {
                            Layout.fillWidth: true
                            anchors.verticalCenter: undefined
                            text: Wallpaper.images.length + " images"
                            color: Theme.dimmed
                            font.weight: Font.Normal
                            font.pixelSize: 11
                        }

                        Pill {
                            implicitHeight: Theme.ps(24)
                            padding: Theme.ps(12)
                            color: hovered ? Qt.lighter(Theme.card, 1.3) : Theme.card
                            onClicked: Wallpaper.random()
                            Label { text: "Random"; font.weight: Font.Normal }
                        }
                        // Toggles random on startup, accent colour while on
                        Pill {
                            implicitHeight: Theme.ps(24)
                            padding: Theme.ps(8)
                            color: hovered ? Qt.lighter(Theme.card, 1.3) : Theme.card
                            onClicked: Wallpaper.toggleRandomOnStartup()
                            LineIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "shuffle"
                                color: Wallpaper.randomOnStartup ? Theme.accent : Theme.foreground
                            }
                        }
                        Pill {
                            implicitHeight: Theme.ps(24)
                            padding: Theme.ps(8)
                            color: hovered ? Qt.lighter(Theme.card, 1.3) : Theme.card
                            onClicked: root.open = false
                            LineIcon { name: "close" }
                        }
                    }

                    GridView {
                        id: grid
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        readonly property int columns: 4
                        cellWidth: Math.floor(width / columns)
                        cellHeight: Math.round(cellWidth * 0.62)
                        clip: true
                        // Touchpad glide: moderate deceleration, no overshoot at the ends
                        boundsBehavior: Flickable.StopAtBounds
                        flickDeceleration: 1800
                        maximumFlickVelocity: 6000
                        // Load thumbnails two rows ahead so they don't pop in while scrolling
                        cacheBuffer: cellHeight * 2
                        keyNavigationEnabled: true
                        focus: true
                        model: Wallpaper.images
                        currentIndex: Math.max(0, Wallpaper.images.indexOf(Wallpaper.current))

                        Keys.onReturnPressed: if (currentItem) Wallpaper.set(currentItem.path)
                        Keys.onEnterPressed: if (currentItem) Wallpaper.set(currentItem.path)
                        Keys.onEscapePressed: root.open = false
                        Component.onCompleted: forceActiveFocus()
                        // The view moves contentY itself here; a running wheel animation would fight it
                        onCurrentIndexChanged: { scrollAnim.stop(); touchSmooth.stop(); cancelFlick() }
                        onMovementStarted: { scrollAnim.stop(); touchSmooth.stop() }

                        delegate: Item {
                            id: cell
                            required property string modelData
                            required property int index
                            readonly property string path: modelData
                            readonly property bool isCurrent: Wallpaper.current === modelData
                            width: grid.cellWidth
                            height: grid.cellHeight

                            ClippingRectangle {
                                id: thumb
                                anchors.fill: parent
                                anchors.margins: 6
                                radius: 6
                                color: Theme.card

                                Image {
                                    anchors.fill: parent
                                    // Preview from the cache, empty until it is made
                                    source: Wallpaper.thumbs[cell.modelData] ? Wallpaper.thumb(cell.modelData) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    opacity: status === Image.Ready ? (mouse.containsMouse || cell.isCurrent ? 1 : 0.8) : 0
                                    Behavior on opacity { NumberAnimation { duration: 150 } }
                                }
                            }

                            // Current image in accent colour, keyboard selection subtle
                            Rectangle {
                                anchors.fill: thumb
                                anchors.margins: -3
                                radius: 9
                                color: "transparent"
                                border.width: cell.isCurrent ? 3 : (grid.currentIndex === cell.index ? 2 : 0)
                                border.color: cell.isCurrent ? Theme.accent : Theme.dimmed
                            }

                            MouseArea {
                                id: mouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                // No currentIndex on hover: the view would jump to a half visible cell
                                onClicked: Wallpaper.set(cell.modelData)
                            }
                        }

                        NumberAnimation {
                            id: scrollAnim
                            target: grid
                            property: "contentY"
                            duration: 220
                            easing.type: Easing.OutCubic
                        }

                        function clampY(y) {
                            return Math.max(originY, Math.min(y, originY + contentHeight - height))
                        }

                        // Mouse wheel: one row per notch, animated and aligned to rows.
                        // Touchpad (pixelDelta or scroll phase): follows the finger, glides on at the end.
                        // parent: grid keeps it out of the scrolling contentItem
                        MouseArea {
                            id: wheelArea
                            parent: grid
                            anchors.fill: parent
                            acceptedButtons: Qt.NoButton
                            // Touchpad: content px per finger px, smoothed speed (px/s) and its last update
                            readonly property real touchFactor: 3
                            property real velocity: 0
                            property double lastTime: 0
                            property real touchTarget: 0

                            // Runs only while contentY is still catching up with touchTarget
                            FrameAnimation {
                                id: touchSmooth
                                onTriggered: {
                                    const d = wheelArea.touchTarget - grid.contentY
                                    if (Math.abs(d) < 0.5) {
                                        grid.contentY = wheelArea.touchTarget
                                        stop()
                                    } else {
                                        grid.contentY += d * (1 - Math.exp(-frameTime * 28))
                                    }
                                }
                            }

                            onWheel: (wheel) => {
                                if (grid.contentHeight <= grid.height) return
                                if (wheel.pixelDelta.y !== 0 || wheel.phase !== Qt.NoScrollPhase) {
                                    scrollAnim.stop()
                                    grid.cancelFlick()
                                    const now = Date.now()
                                    if (wheel.phase === Qt.ScrollEnd) {
                                        // No momentum phase from the compositor: glide on with the smoothed speed,
                                        // decayed by the time since the last movement (finger rested before lifting).
                                        // Without a glide the follow animation just finishes on its own.
                                        const v = velocity * Math.exp(-(now - lastTime) / 60)
                                        if (Math.abs(v) > 700) {
                                            touchSmooth.stop()
                                            grid.flick(0, v)
                                        }
                                        velocity = 0
                                        return
                                    }
                                    if (wheel.phase === Qt.ScrollBegin) {
                                        velocity = 0
                                        lastTime = now
                                    }
                                    const dy = wheel.pixelDelta.y * touchFactor
                                    if (dy !== 0) {
                                        // px/s, exponentially smoothed; dt floored as events arrive bundled
                                        const dt = Math.max(4, now - lastTime)
                                        velocity = velocity * 0.7 + (dy / dt * 1000) * 0.3
                                        lastTime = now
                                        // Deltas add up on a target; the frame animation eases contentY towards it
                                        if (!touchSmooth.running) touchTarget = grid.contentY
                                        touchTarget = grid.clampY(touchTarget - dy)
                                        touchSmooth.start()
                                    }
                                    return
                                }
                                // Horizontal wheel: nothing to scroll
                                if (wheel.angleDelta.y === 0) return
                                touchSmooth.stop()
                                grid.cancelFlick()
                                const from = scrollAnim.running ? scrollAnim.to : grid.contentY
                                let y = from - wheel.angleDelta.y / 120 * grid.cellHeight
                                // Whole notches snap to rows, fine-grained wheels stay proportional
                                if (wheel.angleDelta.y % 120 === 0)
                                    y = grid.originY + Math.round((y - grid.originY) / grid.cellHeight) * grid.cellHeight
                                scrollAnim.stop()
                                scrollAnim.from = grid.contentY
                                scrollAnim.to = grid.clampY(y)
                                scrollAnim.start()
                            }
                        }

                        // Thin scroll indicator on the right edge
                        Rectangle {
                            parent: grid
                            visible: grid.contentHeight > grid.height
                            x: grid.width - width - 1
                            y: grid.visibleArea.yPosition * grid.height
                            width: 4
                            height: grid.visibleArea.heightRatio * grid.height
                            radius: 2
                            color: Theme.dimmed
                            opacity: grid.moving || scrollAnim.running ? 0.8 : 0.35
                            Behavior on opacity { NumberAnimation { duration: 200 } }
                        }
                    }
                }
            }
        }
    }
}

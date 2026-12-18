// Lock screen widgets: a grid of glass cards in the middle of the screen, two equally wide columns with the
// same gap both ways. Top row: clock and system. Bottom row: the login card (content from outside) across
// both columns. While music is playing or paused, the login card slides into the right column under the
// system card and the media card fades in on the left under the clock; then all four cards are the same size.
// The grid never changes size, so clock and system never move.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs

Item {
    id: root
    default property alias extra: loginPanel.content
    // Strongly blurred background the cards show under their glass (null: plain glass)
    property Item backdrop: null
    readonly property var player: Media.active
    // Music card shown
    readonly property bool music: player !== null
    // Size of one card and the gap between them
    readonly property int colWidth: 330
    readonly property int rowHeight: 200
    readonly property int gap: 20

    // Only measure storage and uptime while the widgets are visible
    Component.onCompleted: SysStats.users++
    Component.onDestruction: SysStats.users--

    SystemClock { id: clock; precision: SystemClock.Minutes }

    component Meter: ColumnLayout {
        property string label
        property string detail
        property real value
        Layout.fillWidth: true
        spacing: 4
        RowLayout {
            Layout.fillWidth: true
            Txt { text: label; color: LockTheme.fg; font.pixelSize: 13 }
            Item { Layout.fillWidth: true }
            Txt { text: detail; color: LockTheme.fg2; font.pixelSize: 12 }
        }
        Rectangle {
            Layout.fillWidth: true; implicitHeight: 4; radius: 2; color: LockTheme.alpha(LockTheme.fg, 0.14)
            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, value)); height: parent.height; radius: 2
                color: value > 0.85 ? LockTheme.red : LockTheme.accent
                Behavior on width { Anim {} }
            }
        }
    }

    Item {
        id: grid
        anchors.centerIn: parent
        width: root.colWidth * 2 + root.gap
        height: root.rowHeight * 2 + root.gap

        // Clock: the largest element
        GlassPanel {
            id: clockPanel
            backdrop: root.backdrop
            width: root.colWidth
            height: root.rowHeight
            spacing: 4
            Txt {
                Layout.alignment: Qt.AlignHCenter
                text: Qt.formatTime(clock.date, "HH:mm")
                color: LockTheme.fg; font.pixelSize: 84; font.weight: Font.Medium
            }
            Txt {
                Layout.alignment: Qt.AlignHCenter
                text: clock.date.toLocaleDateString(Qt.locale("en_US"), "dddd, MMMM d, yyyy")
                color: LockTheme.fg; font.pixelSize: 15
            }
            Txt {
                Layout.alignment: Qt.AlignHCenter
                text: "Up for " + SysStats.uptime
                color: LockTheme.fg2; font.pixelSize: 12
            }
        }

        // System
        GlassPanel {
            id: systemPanel
            backdrop: root.backdrop
            fill: true
            spacing: 9
            x: root.colWidth + root.gap
            width: root.colWidth
            height: root.rowHeight
            Meter { label: "CPU"; value: SysStats.cpu; detail: Math.round(SysStats.cpu * 100) + " %" }
            Meter { label: "RAM"; value: SysStats.mem; detail: SysStats.memText }
            Meter { label: "Storage"; value: SysStats.disk; detail: SysStats.diskText }
        }

        // Media: small cover, title, artist and buttons next to it. The cover colours flow into the card.
        // Without music fully hidden (no clicks); disabled already while it fades out
        GlassPanel {
            id: media
            backdrop: root.backdrop
            readonly property var player: root.player
            opacity: root.music ? 1 : 0
            visible: opacity > 0
            enabled: root.music
            Behavior on opacity { Anim { duration: LockTheme.animNormal } }
            glow: player?.trackArtUrl ?? ""
            glowTarget: coverBox
            fill: true
            y: root.rowHeight + root.gap
            width: root.colWidth
            height: root.rowHeight
            RowLayout {
                Layout.fillWidth: true
                spacing: 14
                ClippingRectangle {
                    id: coverBox
                    implicitWidth: 84
                    implicitHeight: 84
                    radius: 10
                    color: LockTheme.alpha(LockTheme.fg, 0.08)
                    Image {
                        id: cover
                        anchors.fill: parent
                        source: media.player?.trackArtUrl ?? ""
                        sourceSize.width: 168
                        sourceSize.height: 168
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                    }
                    Ico { anchors.centerIn: parent; visible: cover.status !== Image.Ready; icon: Icons.music; size: 28; color: LockTheme.fg3 }
                }
                // Title wraps to at most 2 lines, artist 1, then "…"
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 0
                    Txt {
                        Layout.fillWidth: true
                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        maximumLineCount: 2
                        text: media.player?.trackTitle ?? ""
                        // Player data comes from any MPRIS app: never as rich text
                        textFormat: Text.PlainText
                        color: LockTheme.fg; font.pixelSize: 14; font.weight: Font.Medium
                    }
                    Txt {
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        visible: text !== ""
                        text: Media.artists(media.player)
                        textFormat: Text.PlainText
                        color: LockTheme.fg2; font.pixelSize: 12
                    }
                    // Left-aligned under title and artist
                    RowLayout {
                        Layout.alignment: Qt.AlignLeft
                        Layout.topMargin: 8
                        spacing: 14
                        Repeater {
                            model: [
                                { icon: Icons.prev, act: () => media.player.previous() },
                                { icon: media.player?.isPlaying ? Icons.pause : Icons.play, act: () => media.player.togglePlaying() },
                                { icon: Icons.next, act: () => media.player.next() }
                            ]
                            Ico {
                                required property var modelData
                                icon: modelData.icon; size: 18
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.modelData.act() }
                            }
                        }
                    }
                }
            }
        }

        // Login card: across both columns, with music only the right one. Only its geometry changes, the
        // content (password field) stays the same item, so it keeps focus and text
        GlassPanel {
            id: loginPanel
            backdrop: root.backdrop
            fill: true
            x: root.music ? root.colWidth + root.gap : 0
            y: root.rowHeight + root.gap
            width: root.music ? root.colWidth : grid.width
            height: root.rowHeight
            Behavior on x { Anim { duration: LockTheme.animNormal } }
            Behavior on width { Anim { duration: LockTheme.animNormal } }
        }
    }
}

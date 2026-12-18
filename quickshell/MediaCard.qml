import QtQuick
import qs.lock

// Music card at the top of the quick settings (like br3-dots): cover, title, artist,
// previous/play/next and progress, with the cover glow. Hidden while nothing plays.
Rectangle {
    id: root

    readonly property var player: Media.active
    readonly property bool hasLength: (player?.lengthSupported ?? false) && (player?.length ?? 0) > 0

    visible: player !== null
    implicitHeight: Theme.ps(88) + (hasLength ? Theme.ps(18) : 0)
    radius: Theme.radius
    color: Qt.rgba(1, 1, 1, 0.05)

    // Position only updates when asked
    Timer {
        running: root.visible && (root.player?.isPlaying ?? false)
        interval: 1000
        repeat: true
        onTriggered: root.player.positionChanged()
    }

    // Colours of the cover bleed into the card (like br3-dots): bigger and stronger than the default,
    // so it fills the corner around the small cover on the dark panel
    CoverGlow {
        source: root.player?.trackArtUrl ?? ""
        target: cover
        size: cover.width * 2.5
        strength: 0.6
        saturation: 0.6
        core: 0.3
    }

    // Square cover
    Rectangle {
        id: cover
        x: Theme.ps(16)
        y: Theme.ps(16)
        width: Theme.ps(56)
        height: Theme.ps(56)
        color: Qt.rgba(1, 1, 1, 0.08)
        clip: true

        Image {
            anchors.fill: parent
            source: root.player?.trackArtUrl ?? ""
            sourceSize.width: 112
            sourceSize.height: 112
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: status === Image.Ready
        }
        LineIcon {
            anchors.centerIn: parent
            visible: !(root.player?.trackArtUrl)
            name: "music"
            color: Theme.dimmed
            size: Theme.ps(22)
        }
    }

    Column {
        anchors.left: cover.right
        anchors.leftMargin: Theme.ps(14)
        anchors.right: buttons.left
        anchors.rightMargin: 7
        anchors.verticalCenter: cover.verticalCenter
        spacing: 3

        Label {
            width: parent.width
            anchors.verticalCenter: undefined
            text: root.player?.trackTitle || "Unknown title"
            // Player data comes from any MPRIS app: never as rich text
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.pixelSize: 13
            font.weight: Font.Bold
        }
        Label {
            width: parent.width
            anchors.verticalCenter: undefined
            text: Media.artists(root.player) || root.player?.identity || ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.dimmed
            font.pixelSize: 10
        }
    }

    // Plain icons like on the lock screen
    Row {
        id: buttons
        anchors.right: parent.right
        anchors.rightMargin: Theme.ps(16)
        anchors.verticalCenter: cover.verticalCenter
        spacing: Theme.ps(14)

        Repeater {
            model: [
                { icon: Icons.prev, act: () => root.player?.previous() },
                { icon: root.player?.isPlaying ? Icons.pause : Icons.play, act: () => root.player?.togglePlaying() },
                { icon: Icons.next, act: () => root.player?.next() }
            ]
            Ico {
                required property var modelData
                icon: modelData.icon
                size: Theme.ps(18)
                color: Theme.foreground
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: modelData.act()
                }
            }
        }
    }

    // Progress
    Rectangle {
        visible: root.hasLength
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.ps(16)
        height: 3
        radius: 1.5
        color: Qt.rgba(1, 1, 1, 0.16)

        Rectangle {
            width: parent.width * Math.min(1, (root.player?.position ?? 0) / Math.max(1, root.player?.length ?? 1))
            height: parent.height
            radius: parent.radius
            color: Theme.accent
        }

        // Taller hit area than the 3 px bar: click or drag to seek
        MouseArea {
            readonly property bool seekable: (root.player?.canSeek ?? false) && root.hasLength

            x: 0
            y: -6
            width: parent.width
            height: 16
            cursorShape: seekable ? Qt.PointingHandCursor : Qt.ArrowCursor

            function seek(mouseX) {
                if (!seekable)
                    return;
                const len = root.player.length;
                root.player.position = Math.max(0, Math.min(1, mouseX / width)) * len;
                root.player.positionChanged(); // refresh the bar now, not on the next timer tick
            }

            onPressed: mouse => seek(mouse.x)
            onPositionChanged: mouse => { if (pressed) seek(mouse.x); }
        }
    }
}

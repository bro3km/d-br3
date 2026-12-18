import QtQuick

// Unfold animation shared by all popups: the visible part grows from the bar edge (top) down
// to the full height like a clip, the content neither moves nor scales. Put it into the overlay
// window at the popup's position (x/y or anchors, not centred vertically) and the popup inside
// (or `parent: reveal.holder` on a popup declared next to it); its size follows the popup.
// `open: false` folds it back; the window must stay until `alive` is false (LazyLoader:
// `active: <open> || keep`, Reveal sets `keep` via onAliveChanged).
Item {
    id: root

    property bool open: true
    // 0 (folded) .. 1 (unfolded)
    property real progress: 0
    // False once the closing animation has ended
    readonly property bool alive: open || progress > 0
    // Full size of the popup, without the unfold
    readonly property real fullWidth: box.childrenRect.width
    readonly property real fullHeight: box.childrenRect.height
    readonly property Item holder: box
    default property alias content: box.data

    width: fullWidth
    height: fullHeight * progress
    // Only while moving, so shadows around the popup are not cut off when it rests
    clip: progress < 1

    function sync() {
        progress = open ? 1 : 0;
    }

    onOpenChanged: sync()
    Component.onCompleted: sync()

    Behavior on progress {
        NumberAnimation {
            duration: root.open ? 200 : 150
            easing.type: Easing.OutCubic
        }
    }

    Item {
        id: box
    }
}

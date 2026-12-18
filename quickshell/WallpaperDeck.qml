import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick

// Wallpaper deck: all wallpapers as a fanned deck of cards, the middle one flat and in front,
// the others tilted away in 3D. ←/→, wheel, drag or a click on a side card moves the deck;
// Enter or a click on the middle card picks it: the card flies back into the background and the
// background shakes and the new wallpaper shows through (quake). Esc closes.
// Toggle: qs ipc call wallpaperdeck toggle   (Ctrl+Super+T)
// Lootbox: qs ipc call wallpaperdeck loot    (Ctrl+Shift+Super+T), see loot below
Scope {
    id: root

    property bool open: false
    // "deck" or "loot" (lootbox, see loot below)
    property string mode: "deck"

    IpcHandler {
        target: "wallpaperdeck"
        function toggle(): void { root.show("deck") }
        function loot(): void { root.show("loot") }
        function open(): void { root.mode = "deck"; root.open = true }
        function close(): void { root.open = false }
    }

    // Lootbox again: three new cards
    signal redeal()

    // Opens in the given mode; the same key again closes the deck and deals the lootbox again,
    // the other key switches
    function show(m) {
        if (open && mode === m) {
            if (m === "loot")
                redeal();
            else
                open = false;
        } else {
            mode = m;
            open = true;
        }
    }

    // Quake: on impact (flyer below) the background shakes. A window on the bottom layer, between
    // awww's wallpaper and the windows, shows the old wallpaper from the pick on, while awww sets
    // the new one underneath without transition. On impact the old image shakes with fading
    // strength and, once awww shows the new one, fades out over it. The window already exists
    // while the deck is open, so the old image is decoded before the pick.
    // (No circle reveal: layers/masks render cropped and zoomed at fractional scaling.)
    property bool quaking: false
    property bool landed: false
    // Old image decoded in the quake window; if not (yet), awww switches only on impact
    property bool oldReady: false
    property bool setPending: false
    property string quakeOld: ""
    property string quakeNew: ""

    signal launched()
    signal hit()

    onOpenChanged: {
        if (open && !quaking)
            quakeOld = Wallpaper.current;
        // Deck closed during the flight: land anyway, or the old image would stay
        if (!open && quaking && !landed) {
            landed = true;
            setPending = false;
            hit();
        }
    }

    LazyLoader {
        active: root.open || root.quaking

        PanelWindow {
            id: qwin

            property real t: 0
            property bool shown: false
            readonly property real fade: Math.pow(1 - t, 2)

            function maybeReveal() {
                if (shown && root.landed && !reveal.running)
                    reveal.start();
            }

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            mask: Region {}
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "quickshell-wallpaper-quake"

            // Old wallpaper, cropped like awww's default resize. Zoomed a little while shaking,
            // so no edge shows; back to 1 when the shake ends.
            Image {
                id: oldImage
                width: qwin.width
                height: qwin.height
                visible: root.quaking
                source: root.quakeOld ? "file://" + root.quakeOld : ""
                sourceSize.height: Math.round(qwin.height * 1.25)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                onStatusChanged: root.oldReady = status === Image.Ready
                Component.onDestruction: root.oldReady = false
                scale: 1 + 0.05 * qwin.fade * (qwin.t > 0 ? 1 : 0)
                x: Theme.ps(22) * qwin.fade * Math.sin(qwin.t * 46)
                y: Theme.ps(16) * qwin.fade * Math.cos(qwin.t * 59)
            }

            NumberAnimation {
                id: shake
                target: qwin
                property: "t"
                from: 0
                to: 1
                duration: 650
            }

            // Fades the old image out once the card has landed and awww shows the new one
            SequentialAnimation {
                id: reveal
                NumberAnimation { target: oldImage; property: "opacity"; from: 1; to: 0; duration: 220; easing.type: Easing.OutQuad }
                ScriptAction { script: { root.quaking = false; root.landed = false } }
            }

            Connections {
                target: root
                function onLaunched() {
                    qwin.shown = false;
                    oldImage.opacity = 1;
                    shownProc.running = true;
                }
                function onHit() {
                    shake.restart();
                    qwin.maybeReveal();
                }
            }

            // Waits (at most 5 s) until awww shows the new image, a moment longer for its frame
            Process {
                id: shownProc
                // awww gets the screen-size copy if there is one (Wallpaper.screenFile)
                command: ["sh", "-c", 'for i in $(seq 100); do awww query 2>/dev/null | grep -qF -- "$1" && break; sleep 0.05; done; sleep 0.05',
                    "sh", Wallpaper.screenFile(root.quakeNew)]
                onExited: { qwin.shown = true; qwin.maybeReveal() }
            }
        }
    }

    LazyLoader {
        active: root.open

        PanelWindow {
            id: win
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: Qt.rgba(0, 0, 0, 0.45)
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-wallpaper-deck"

            // Click beside the cards closes
            MouseArea {
                anchors.fill: parent
                onClicked: if (!flyer.active) root.open = false
            }

            PathView {
                id: deck

                readonly property real cardH: Math.round(Math.min(parent.height * 0.42, Theme.ps(430)))
                readonly property real cardW: Math.round(cardH * 0.62)
                readonly property real midX: width / 2
                readonly property real midY: height / 2
                // Path position of the first neighbours: up to there the cards turn away
                readonly property real step: 1 / Math.max(1, pathItemCount)
                // Height the front card's image is decoded at, the same for the flying card, so it
                // comes from the image cache
                readonly property int fullH: Math.round(cardH * 2)
                // The front card's sharp image waits until the deck has stood still this long, so
                // quick browsing doesn't queue big decodes
                property bool settled: false

                Timer {
                    id: settleTimer
                    interval: 150
                    onTriggered: deck.settled = true
                }
                onMovingChanged: { settled = false; if (!moving) settleTimer.restart() }
                onCurrentIndexChanged: { settled = false; settleTimer.restart() }
                // Until the user moves, the deck follows the current wallpaper once it is known
                property bool moved: false

                function positionTo() {
                    const i = Wallpaper.images.indexOf(Wallpaper.current);
                    if (i >= 0 && i !== currentIndex) {
                        positionViewAtIndex(i, PathView.Center);
                        currentIndex = i;
                    }
                }

                // Only as high as the cards: PathView takes presses itself, above and below closes
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                // In the lower half of the screen
                anchors.verticalCenterOffset: Math.round(parent.height * 0.17)
                height: cardH + Theme.ps(80)
                model: Wallpaper.images
                pathItemCount: Math.min(count, 11)
                cacheItemCount: 4
                preferredHighlightBegin: 0.5
                preferredHighlightEnd: 0.5
                highlightRangeMode: PathView.StrictlyEnforceRange
                highlightMoveDuration: 260
                snapMode: PathView.SnapToItem
                visible: root.mode === "deck"
                focus: visible
                enabled: visible && !flyer.active

                Component.onCompleted: { positionTo(); if (visible) forceActiveFocus() }
                onVisibleChanged: if (visible) forceActiveFocus()
                onMovementStarted: moved = true

                Connections {
                    target: Wallpaper
                    function onCurrentChanged() { if (!deck.moved) deck.positionTo() }
                    function onImagesChanged() { if (!deck.moved) deck.positionTo() }
                }

                Keys.onLeftPressed: { moved = true; decrementCurrentIndex() }
                Keys.onRightPressed: { moved = true; incrementCurrentIndex() }
                Keys.onReturnPressed: flyer.launch(currentItem)
                Keys.onEnterPressed: flyer.launch(currentItem)
                Keys.onEscapePressed: root.open = false

                // Middle card flat and in front; the first neighbours already tilted, the rest
                // fanned out towards the edges. Attributes are interpolated between the points.
                path: Path {
                    startX: deck.midX - deck.width * 0.46; startY: deck.midY
                    PathAttribute { name: "rot"; value: 62 }
                    PathAttribute { name: "sc"; value: 0.74 }
                    PathAttribute { name: "flat"; value: 0 }
                    PathAttribute { name: "zz"; value: 0 }
                    PathAttribute { name: "shade"; value: 0.45 }

                    PathLine { x: deck.midX - deck.cardW * 0.85; y: deck.midY }
                    PathPercent { value: 0.5 - deck.step }
                    PathAttribute { name: "rot"; value: 44 }
                    PathAttribute { name: "sc"; value: 0.9 }
                    PathAttribute { name: "flat"; value: 0 }
                    PathAttribute { name: "zz"; value: 50 }
                    PathAttribute { name: "shade"; value: 0.2 }

                    PathLine { x: deck.midX; y: deck.midY }
                    PathPercent { value: 0.5 }
                    PathAttribute { name: "rot"; value: 0 }
                    PathAttribute { name: "sc"; value: 1 }
                    PathAttribute { name: "flat"; value: 1 }
                    PathAttribute { name: "zz"; value: 100 }
                    PathAttribute { name: "shade"; value: 0 }

                    PathLine { x: deck.midX + deck.cardW * 0.85; y: deck.midY }
                    PathPercent { value: 0.5 + deck.step }
                    PathAttribute { name: "rot"; value: -44 }
                    PathAttribute { name: "sc"; value: 0.9 }
                    PathAttribute { name: "flat"; value: 0 }
                    PathAttribute { name: "zz"; value: 50 }
                    PathAttribute { name: "shade"; value: 0.2 }

                    PathLine { x: deck.midX + deck.width * 0.46; y: deck.midY }
                    PathPercent { value: 1 }
                    PathAttribute { name: "rot"; value: -62 }
                    PathAttribute { name: "sc"; value: 0.74 }
                    PathAttribute { name: "flat"; value: 0 }
                    PathAttribute { name: "zz"; value: 0 }
                    PathAttribute { name: "shade"; value: 0.45 }
                }

                delegate: Item {
                    id: card

                    required property string modelData
                    required property int index
                    readonly property bool front: PathView.isCurrentItem
                    readonly property bool isCurrent: Wallpaper.current === modelData
                    // Small fixed tilt per card, like a hand-laid deck; gone in the middle
                    readonly property real tilt: ((index * 7) % 9 - 4) * 0.8

                    width: deck.cardW
                    height: deck.cardH
                    z: PathView.zz ?? 0
                    // Its copy flies (flyer), the card itself stays behind empty
                    opacity: flyer.active && flyer.path === modelData ? 0 : 1
                    scale: PathView.sc ?? 1
                    transform: [
                        Rotation {
                            origin.x: card.width / 2
                            origin.y: card.height / 2
                            axis { x: 0; y: 1; z: 0 }
                            angle: card.PathView.rot ?? 0
                        },
                        Rotation {
                            origin.x: card.width / 2
                            origin.y: card.height / 2
                            angle: (1 - (card.PathView.flat ?? 1)) * card.tilt
                        }
                    ]

                    ClippingRectangle {
                        id: face
                        anchors.fill: parent
                        radius: Theme.radius
                        color: Theme.card

                        // Preview from Wallpaper.qml's cache (landscape, cropped to the card). Loaded
                        // synchronously: small (480x300), and async it would wait behind the big
                        // decodes (front card, quake window) in the one image loader thread
                        Image {
                            anchors.fill: parent
                            source: Wallpaper.thumbs[card.modelData] ? Wallpaper.thumb(card.modelData) : ""
                            fillMode: Image.PreserveAspectCrop
                        }

                        // Sharp image for the front card only, once the deck stands still
                        Image {
                            anchors.fill: parent
                            source: card.front && deck.settled ? "file://" + card.modelData : ""
                            sourceSize.height: deck.fullH
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            opacity: status === Image.Ready ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: 200 } }
                        }

                        // Cards further back darker
                        Rectangle {
                            anchors.fill: parent
                            color: "black"
                            opacity: card.PathView.shade ?? 0
                        }
                    }

                    // The wallpaper that is set now
                    Rectangle {
                        anchors.fill: face
                        anchors.margins: -3
                        radius: Theme.radius + 3
                        color: "transparent"
                        visible: card.isCurrent
                        border.width: 3
                        border.color: Theme.accent
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            deck.moved = true;
                            if (card.front)
                                flyer.launch(card);
                            else
                                deck.currentIndex = card.index;
                        }
                    }
                }

                // Wheel: one card per notch; touchpad: one card per 60 px
                WheelHandler {
                    property real acc: 0
                    onWheel: (wheel) => {
                        const d = wheel.pixelDelta.x !== 0 || wheel.pixelDelta.y !== 0
                            ? (Math.abs(wheel.pixelDelta.x) > Math.abs(wheel.pixelDelta.y) ? -wheel.pixelDelta.x : -wheel.pixelDelta.y) / 60
                            : -(wheel.angleDelta.y || wheel.angleDelta.x) / 120;
                        acc += d;
                        while (acc >= 1) { acc -= 1; deck.moved = true; deck.incrementCurrentIndex() }
                        while (acc <= -1) { acc += 1; deck.moved = true; deck.decrementCurrentIndex() }
                    }
                }
            }

            // Lootbox (Ctrl+Shift+Super+T): a card pack drops in. Four kinds, the better the rarer:
            // brown 50 %, green 30 %, blue 15 %, gold 5 %; its cards come from the wallpapers of its
            // tier (Wallpaper.tier: by resolution), the better ones with more effects. Enter, Space or a click tears it
            // open: it shakes, the top strip rips off and three random cards (not the current
            // wallpaper) fly out face down, line up side by side and turn over one after the other.
            // Click, 1/2/3 or ←/→ + Enter picks one (same flight and impact as the deck), the
            // hotkey again brings a new pack, Esc closes.
            Item {
                id: loot

                // Cards on the table, and the ones still in the pack
                property var cards: []
                property var pending: []
                // "pack", "tearing" or "open"
                property string phase: "pack"
                property int selected: 1
                // Pack kind: index into tiers
                property int tier: 0
                readonly property var tiers: [
                    { light: "#c08a52", dark: "#4a2c14", fg: "#f6e6d2" },
                    { light: "#62d483", dark: "#1a5a2b", fg: "#ecfff1" },
                    { light: "#62b0ff", dark: "#15387a", fg: "#ecf5ff" },
                    { light: "#ffe58a", dark: "#a06c0c", fg: "#3a2600" }
                ]
                readonly property var tc: tiers[tier]
                // Cards turned over: picking is possible once all are
                property int revealed: 0
                readonly property real cx: win.width / 2
                readonly property real cy: deck.y + deck.height / 2

                function deal() {
                    const r = Math.random();
                    tier = r < 0.5 ? 0 : r < 0.8 ? 1 : r < 0.95 ? 2 : 3;
                    const all = Wallpaper.images.filter(p => p !== Wallpaper.current);
                    const picked = [];
                    // From its tier; if that has fewer than three, the nearest tiers fill up
                    const order = [0, 1, 2, 3].sort((a, b) => Math.abs(a - tier) - Math.abs(b - tier) || b - a);
                    for (const t of order) {
                        const pool = all.filter(p => Wallpaper.tier(p) === t);
                        while (picked.length < 3 && pool.length > 0)
                            picked.push(pool.splice(Math.floor(Math.random() * pool.length), 1)[0]);
                    }
                    tearAnim.stop();
                    cards = [];
                    pending = picked;
                    revealed = 0;
                    selected = Math.min(1, picked.length - 1);
                    phase = "pack";
                    pack.reset();
                    packIn.restart();
                }

                function tear() {
                    if (phase !== "pack" || pending.length === 0)
                        return;
                    phase = "tearing";
                    packIn.stop();
                    tearAnim.restart();
                }

                function pick(i) {
                    if (phase !== "open" || revealed < cards.length || i < 0 || i >= cards.length)
                        return;
                    flyer.launch(lootRepeater.itemAt(i));
                }

                anchors.fill: parent
                visible: root.mode === "loot"
                enabled: visible && !flyer.active
                focus: visible

                Component.onCompleted: if (visible) { deal(); forceActiveFocus() }
                onVisibleChanged: if (visible) { deal(); forceActiveFocus() }

                Keys.onLeftPressed: selected = Math.max(0, selected - 1)
                Keys.onRightPressed: selected = Math.min(cards.length - 1, selected + 1)
                Keys.onReturnPressed: phase === "pack" ? tear() : pick(selected)
                Keys.onEnterPressed: phase === "pack" ? tear() : pick(selected)
                Keys.onSpacePressed: tear()
                Keys.onEscapePressed: root.open = false
                Keys.onPressed: event => {
                    if (event.key >= Qt.Key_1 && event.key <= Qt.Key_3) {
                        pick(event.key - Qt.Key_1);
                        event.accepted = true;
                    }
                }

                Connections {
                    target: root
                    function onRedeal() { if (loot.visible && !flyer.active) loot.deal() }
                }

                // The pack: foil in the accent colour, a strip on top that tears off
                Item {
                    id: pack

                    // Offsets: dropping in, floating, shaking, falling away after tearing
                    property real enter: 0
                    property real bob: 0
                    property real shakeX: 0
                    property real drop: 0
                    readonly property real stripH: Math.round(height * 0.14)

                    function reset() {
                        enter = win.height;
                        drop = 0;
                        shakeX = 0;
                        opacity = 1;
                        strip.x = 0;
                        strip.y = 0;
                        strip.opacity = 1;
                        stripTurn.angle = 0;
                        openFlash.opacity = 0;
                    }

                    width: Math.round(deck.cardW * 1.18)
                    height: Math.round(deck.cardH * 1.12)
                    x: loot.cx - width / 2 + shakeX
                    y: loot.cy - height / 2 + enter + bob + drop
                    visible: opacity > 0

                    // Light rays turning behind the pack: gold only
                    Item {
                        id: rays
                        anchors.centerIn: parent
                        width: pack.height * 2.4
                        height: width
                        visible: loot.tier === 3
                        opacity: 0.55
                        RotationAnimation on rotation {
                            running: rays.visible
                            loops: Animation.Infinite
                            from: 0
                            to: 360
                            duration: 14000
                        }
                        Repeater {
                            model: 14
                            Rectangle {
                                required property int index
                                x: rays.width / 2 - width / 2
                                y: 0
                                width: Theme.ps(index % 2 ? 14 : 26)
                                height: rays.height / 2
                                transformOrigin: Item.Bottom
                                rotation: index * 360 / 14
                                gradient: Gradient {
                                    GradientStop { position: 0; color: "transparent" }
                                    GradientStop { position: 1; color: Qt.rgba(1, 0.9, 0.55, 0.9) }
                                }
                            }
                        }
                    }

                    // Glow around the pack, stronger and pulsing the better it is (not brown)
                    Repeater {
                        model: loot.tier > 0 ? 4 : 0
                        Rectangle {
                            required property int index
                            readonly property real grow: Theme.ps(8 + index * 12) * (0.7 + loot.tier * 0.3)
                            x: -grow
                            y: -grow
                            width: pack.width + grow * 2
                            height: pack.height + grow * 2
                            radius: Theme.radius + grow
                            color: loot.tc.light
                            opacity: (0.05 + loot.tier * 0.04) * glowPulse.value
                        }
                    }
                    QtObject {
                        id: glowPulse
                        property real value: 1
                        SequentialAnimation on value {
                            running: loot.tier > 0 && loot.phase === "pack"
                            loops: Animation.Infinite
                            NumberAnimation { to: 0.45; duration: 1000 - loot.tier * 150; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 1; duration: 1000 - loot.tier * 150; easing.type: Easing.InOutSine }
                        }
                    }

                    // Twinkling stars around the pack: blue a few, gold many
                    Repeater {
                        model: loot.tier >= 2 ? (loot.tier === 3 ? 14 : 7) : 0
                        Text {
                            id: star
                            required property int index
                            readonly property real a: index * 2.4
                            readonly property real dist: 0.62 + (index % 3) * 0.12
                            x: pack.width / 2 + Math.cos(a) * pack.width * dist * 1.1 - width / 2
                            y: pack.height / 2 + Math.sin(a) * pack.height * dist * 0.75 - height / 2
                            text: "✦"
                            color: index % 2 ? "white" : loot.tc.light
                            font.pixelSize: Theme.ps(10 + (index % 4) * 5)
                            opacity: 0
                            scale: 0.4
                            SequentialAnimation {
                                running: star.visible && loot.phase === "pack"
                                loops: Animation.Infinite
                                PauseAnimation { duration: (star.index * 370) % 1300 }
                                ParallelAnimation {
                                    NumberAnimation { target: star; property: "opacity"; to: 1; duration: 260; easing.type: Easing.OutQuad }
                                    NumberAnimation { target: star; property: "scale"; to: 1.1; duration: 260; easing.type: Easing.OutBack }
                                    NumberAnimation { target: star; property: "rotation"; to: 45; duration: 520 }
                                }
                                ParallelAnimation {
                                    NumberAnimation { target: star; property: "opacity"; to: 0; duration: 380; easing.type: Easing.InQuad }
                                    NumberAnimation { target: star; property: "scale"; to: 0.4; duration: 380 }
                                }
                                PropertyAction { target: star; property: "rotation"; value: 0 }
                                PauseAnimation { duration: 500 + (star.index * 230) % 900 }
                            }
                        }
                    }

                    // Body below the tear line
                    Rectangle {
                        id: body
                        y: pack.stripH
                        width: parent.width
                        height: parent.height - pack.stripH
                        radius: Theme.radius
                        clip: true
                        border.width: Theme.ps(2)
                        border.color: Qt.lighter(loot.tc.light, 1.3)
                        gradient: Gradient {
                            GradientStop { position: 0; color: loot.tc.light }
                            GradientStop { position: 1; color: loot.tc.dark }
                        }

                        Column {
                            anchors.centerIn: parent
                            spacing: Theme.ps(6)
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "?"
                                color: loot.tc.fg
                                font.family: Theme.font
                                font.weight: Font.Black
                                font.pixelSize: Math.round(pack.height * 0.3)
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "WALLPAPER"
                                color: loot.tc.fg
                                opacity: 0.75
                                font.family: Theme.font
                                font.weight: Font.Bold
                                font.letterSpacing: Theme.ps(3)
                                font.pixelSize: Theme.ps(13)
                            }
                        }

                        // Foil shine sweeping across now and then
                        Rectangle {
                            id: shine
                            width: parent.width * 0.35
                            height: parent.height * 2
                            y: -parent.height / 2
                            rotation: 25
                            color: "white"
                            opacity: 0.2 + loot.tier * 0.06
                            SequentialAnimation on x {
                                running: loot.phase === "pack"
                                loops: Animation.Infinite
                                NumberAnimation { from: -body.width; to: body.width * 1.6; duration: 900 - loot.tier * 120; easing.type: Easing.InOutQuad }
                                PauseAnimation { duration: 1400 - loot.tier * 350 }
                            }
                        }
                    }

                    // Tear line
                    Row {
                        y: pack.stripH - 1
                        x: Theme.ps(6)
                        spacing: Theme.ps(5)
                        visible: strip.opacity > 0.5
                        Repeater {
                            model: Math.max(0, Math.floor((pack.width - Theme.ps(12)) / Theme.ps(11)))
                            Rectangle { width: Theme.ps(6); height: 2; color: loot.tc.dark }
                        }
                    }

                    // Strip that rips off
                    Rectangle {
                        id: strip
                        width: parent.width
                        height: pack.stripH + Theme.radius
                        radius: Theme.radius
                        color: Qt.lighter(loot.tc.light, 1.15)
                        border.width: Theme.ps(2)
                        border.color: Qt.lighter(loot.tc.light, 1.3)
                        transform: Rotation {
                            id: stripTurn
                            origin.x: 0
                            origin.y: pack.stripH
                        }
                    }

                    // Light bursting out of the opened pack
                    Rectangle {
                        id: openFlash
                        readonly property real d: pack.width * (1.4 + loot.tier * 0.45)
                        x: pack.width / 2 - d / 2
                        y: pack.stripH - d / 2
                        width: d
                        height: d
                        radius: d / 2
                        color: Qt.lighter(loot.tc.light, 1.3)
                        opacity: 0
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: loot.tear()
                    }

                    // Floating while waiting
                    SequentialAnimation on bob {
                        running: loot.phase === "pack"
                        loops: Animation.Infinite
                        NumberAnimation { from: 0; to: -Theme.ps(10); duration: 900; easing.type: Easing.InOutSine }
                        NumberAnimation { from: -Theme.ps(10); to: 0; duration: 900; easing.type: Easing.InOutSine }
                    }
                }

                NumberAnimation {
                    id: packIn
                    target: pack
                    property: "enter"
                    to: 0
                    duration: 450
                    easing.type: Easing.OutBack
                    easing.overshoot: 1.1
                }

                SequentialAnimation {
                    id: tearAnim

                    // Shakes in the hands
                    SequentialAnimation {
                        loops: 2 + loot.tier
                        NumberAnimation { target: pack; property: "shakeX"; to: Theme.ps(5 + loot.tier * 2); duration: 30 }
                        NumberAnimation { target: pack; property: "shakeX"; to: -Theme.ps(5 + loot.tier * 2); duration: 60 }
                        NumberAnimation { target: pack; property: "shakeX"; to: 0; duration: 30 }
                    }
                    // Strip rips off to the top right, light bursts out, the cards come out
                    ScriptAction { script: { loot.cards = loot.pending; loot.phase = "open" } }
                    ParallelAnimation {
                        NumberAnimation { target: stripTurn; property: "angle"; to: -35; duration: 300; easing.type: Easing.OutCubic }
                        NumberAnimation { target: strip; property: "x"; to: Theme.ps(160); duration: 340; easing.type: Easing.OutCubic }
                        NumberAnimation { target: strip; property: "y"; to: -Theme.ps(220); duration: 340; easing.type: Easing.OutCubic }
                        NumberAnimation { target: strip; property: "opacity"; to: 0; duration: 340; easing.type: Easing.InQuad }
                        SequentialAnimation {
                            NumberAnimation { target: openFlash; property: "opacity"; to: 0.85; duration: 60 }
                            NumberAnimation { target: openFlash; property: "opacity"; to: 0; duration: 320; easing.type: Easing.OutQuad }
                        }
                        // The empty pack falls away
                        SequentialAnimation {
                            PauseAnimation { duration: 120 }
                            ParallelAnimation {
                                NumberAnimation { target: pack; property: "drop"; to: Theme.ps(140); duration: 380; easing.type: Easing.InQuad }
                                NumberAnimation { target: pack; property: "opacity"; to: 0; duration: 380; easing.type: Easing.InQuad }
                            }
                        }
                    }
                }

                Repeater {
                    id: lootRepeater
                    model: loot.cards

                    Item {
                        id: lcard

                        required property string modelData
                        required property int index
                        // 0: face down, 180: face up
                        property real flip: 0
                        property real lift: 0
                        // Offset from its place and size while coming out of the pack
                        property real ox: 0
                        property real oy: 0
                        property real grow: 1
                        readonly property bool chosen: loot.selected === index && loot.revealed >= loot.cards.length
                        readonly property real gap: Theme.ps(36)
                        readonly property real homeX: win.width / 2 + (index - (loot.cards.length - 1) / 2) * (width + gap) - width / 2
                        readonly property real homeY: loot.cy - height / 2

                        width: deck.cardW
                        height: deck.cardH
                        x: homeX + ox
                        y: homeY + oy - lift
                        z: chosen ? 3 : 2
                        scale: (chosen ? 1.06 : 1) * grow
                        // Its copy flies (flyer), the card itself stays behind empty
                        opacity: flyer.active && flyer.path === modelData ? 0 : 1

                        transform: [
                            Rotation {
                                id: dealTilt
                                origin.x: lcard.width / 2
                                origin.y: lcard.height / 2
                                angle: 0
                            },
                            Rotation {
                                origin.x: lcard.width / 2
                                origin.y: lcard.height / 2
                                axis { x: 0; y: 1; z: 0 }
                                angle: lcard.flip
                            }
                        ]

                        // Back: dark card with an accent frame and a question mark
                        Rectangle {
                            anchors.fill: parent
                            visible: lcard.flip < 90
                            radius: Theme.radius
                            color: Theme.card
                            border.width: Theme.ps(2)
                            border.color: loot.tc.light

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: Theme.ps(10)
                                radius: Theme.radius - 2
                                color: "transparent"
                                border.width: 1
                                border.color: Qt.alpha(loot.tc.light, 0.4)
                            }
                            Text {
                                anchors.centerIn: parent
                                text: "?"
                                color: loot.tc.light
                                font.family: Theme.font
                                font.weight: Font.Bold
                                font.pixelSize: Math.round(lcard.height * 0.3)
                            }
                        }

                        // Front: the wallpaper (turned by 180, so it reads right when face up)
                        ClippingRectangle {
                            anchors.fill: parent
                            visible: lcard.flip >= 90
                            radius: Theme.radius
                            color: Theme.card
                            transform: Rotation {
                                origin.x: lcard.width / 2
                                origin.y: lcard.height / 2
                                axis { x: 0; y: 1; z: 0 }
                                angle: 180
                            }

                            Image {
                                anchors.fill: parent
                                source: Wallpaper.thumbs[lcard.modelData] ? Wallpaper.thumb(lcard.modelData) : ""
                                fillMode: Image.PreserveAspectCrop
                            }
                            Image {
                                anchors.fill: parent
                                source: "file://" + lcard.modelData
                                sourceSize.height: deck.fullH
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                opacity: status === Image.Ready ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 150 } }
                            }
                        }

                        // Selection frame
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -3
                            radius: Theme.radius + 3
                            color: "transparent"
                            visible: lcard.chosen
                            border.width: 3
                            border.color: loot.tc.light
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: if (loot.revealed >= loot.cards.length) loot.selected = lcard.index
                            onClicked: loot.pick(lcard.index)
                        }

                        // Out of the pack's opening: up first, then to its place, then turned over
                        SequentialAnimation {
                            running: true
                            PropertyAction { target: lcard; property: "flip"; value: 0 }
                            PropertyAction { target: lcard; property: "grow"; value: 0.45 }
                            PropertyAction { target: lcard; property: "ox"; value: loot.cx - (lcard.homeX + lcard.width / 2) }
                            PropertyAction { target: lcard; property: "oy"; value: pack.y + pack.stripH - (lcard.homeY + lcard.height / 2) }
                            PropertyAction { target: dealTilt; property: "angle"; value: (lcard.index - 1) * 18 }
                            PauseAnimation { duration: lcard.index * 70 }
                            ParallelAnimation {
                                NumberAnimation { target: lcard; property: "oy"; to: pack.y + pack.stripH - (lcard.homeY + lcard.height / 2) - Theme.ps(230); duration: 200; easing.type: Easing.OutCubic }
                                NumberAnimation { target: lcard; property: "grow"; to: 0.8; duration: 200; easing.type: Easing.OutCubic }
                            }
                            ParallelAnimation {
                                NumberAnimation { target: lcard; property: "ox"; to: 0; duration: 340; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
                                NumberAnimation { target: lcard; property: "oy"; to: 0; duration: 340; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
                                NumberAnimation { target: lcard; property: "grow"; to: 1; duration: 340; easing.type: Easing.OutCubic }
                                NumberAnimation { target: dealTilt; property: "angle"; to: 0; duration: 340; easing.type: Easing.OutCubic }
                            }
                            PauseAnimation { duration: 100 + lcard.index * 150 }
                            ParallelAnimation {
                                NumberAnimation { target: lcard; property: "flip"; to: 180; duration: 360; easing.type: Easing.InOutCubic }
                                SequentialAnimation {
                                    NumberAnimation { target: lcard; property: "lift"; to: Theme.ps(24); duration: 180; easing.type: Easing.OutQuad }
                                    NumberAnimation { target: lcard; property: "lift"; to: 0; duration: 180; easing.type: Easing.InQuad }
                                }
                            }
                            ScriptAction { script: loot.revealed += 1 }
                        }
                    }
                }

                // Name of the selected card
                Label {
                    anchors.verticalCenter: undefined
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: deck.y + deck.height
                    visible: loot.phase === "open" && loot.revealed >= loot.cards.length
                    text: {
                        const p = loot.cards[loot.selected] ?? "";
                        return p.substring(p.lastIndexOf("/") + 1);
                    }
                    color: Theme.dimmed
                    opacity: flyer.active ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                }
            }

            // Name of the front card
            Label {
                visible: root.mode === "deck"
                anchors.verticalCenter: undefined
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: deck.bottom
                text: {
                    const p = deck.count > 0 ? deck.model[deck.currentIndex] ?? "" : "";
                    return p.substring(p.lastIndexOf("/") + 1);
                }
                color: Theme.dimmed
                opacity: flyer.active ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 200 } }
            }

            // Picked card: a copy of it falls away from the viewer into the background, faster and
            // faster, and hits it: flash, shock waves and shards at the point of impact, the
            // background shakes and the new wallpaper shows through (quake window above).
            // The rest of the deck fades meanwhile.
            Item {
                id: flyer

                property string path: ""
                property bool active: false

                function launch(card) {
                    if (active || !card)
                        return;
                    // From the centre: stays right for cards turned in 3D (lootbox)
                    const c = card.mapToItem(null, card.width / 2, card.height / 2);
                    path = card.modelData;
                    x = c.x - card.width / 2;
                    y = c.y - card.height / 2;
                    width = card.width;
                    height = card.height;
                    impact.x = c.x;
                    impact.y = c.y;
                    active = true;
                    // The old image covers the background from now on; awww switches underneath
                    root.quakeNew = path;
                    root.landed = false;
                    root.quaking = true;
                    root.launched();
                    // Hidden under the old image if that is decoded, otherwise on impact
                    root.setPending = !root.oldReady;
                    if (!root.setPending)
                        Wallpaper.set(path, ["--transition-type", "none"]);
                    flight.start();
                }

                visible: active
                z: 100

                ClippingRectangle {
                    anchors.fill: parent
                    radius: Theme.radius
                    color: Theme.card

                    Image {
                        anchors.fill: parent
                        source: flyer.path && Wallpaper.thumbs[flyer.path] ? Wallpaper.thumb(flyer.path) : ""
                        fillMode: Image.PreserveAspectCrop
                    }
                    Image {
                        anchors.fill: parent
                        source: flyer.path ? "file://" + flyer.path : ""
                        sourceSize.height: deck.fullH
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                    }
                }

                SequentialAnimation {
                    id: flight

                    // Falls into the depth, accelerating
                    ParallelAnimation {
                        NumberAnimation { target: flyer; property: "scale"; to: 0.22; duration: 200; easing.type: Easing.InQuad }
                        NumberAnimation { target: deck; property: "opacity"; to: 0; duration: 140; easing.type: Easing.OutQuad }
                        NumberAnimation { target: loot; property: "opacity"; to: 0; duration: 140; easing.type: Easing.OutQuad }
                        ColorAnimation { target: win; property: "color"; to: "transparent"; duration: 200 }
                    }
                    // Impact: the card splats flat and is gone, the effects start
                    ScriptAction {
                        script: {
                            impactAnim.start();
                            root.landed = true;
                            if (root.setPending) {
                                root.setPending = false;
                                Wallpaper.set(flyer.path, ["--transition-type", "none"]);
                            }
                            root.hit();
                        }
                    }
                    ParallelAnimation {
                        NumberAnimation { target: flyer; property: "scale"; to: 0.3; duration: 70; easing.type: Easing.OutQuad }
                        NumberAnimation { target: flyer; property: "opacity"; to: 0; duration: 70 }
                    }
                }
            }

            // Effects at the point of impact, all driven by t (0 to 1)
            Item {
                id: impact

                property real t: 0

                z: 99
                visible: t > 0 && t < 1

                NumberAnimation {
                    id: impactAnim
                    target: impact
                    property: "t"
                    from: 0
                    to: 1
                    duration: 520
                    easing.type: Easing.OutCubic
                    onFinished: root.open = false
                }

                // Flash, like everything here in the accent colour
                Rectangle {
                    readonly property real d: Theme.ps(120) * (0.4 + impact.t * 1.6)
                    x: -d / 2; y: -d / 2; width: d; height: d; radius: d / 2
                    color: Qt.lighter(Theme.accent, 1.3)
                    opacity: 0.75 * Math.pow(1 - impact.t, 3)
                }

                // Two shock waves, the second a bit later and thinner
                Repeater {
                    model: 2
                    Rectangle {
                        required property int index
                        readonly property real tt: Math.max(0, (impact.t - index * 0.12) / (1 - index * 0.12))
                        readonly property real d: Theme.ps(40) + tt * Theme.ps(index ? 620 : 900)
                        x: -d / 2; y: -d / 2; width: d; height: d; radius: d / 2
                        color: "transparent"
                        border.width: Theme.ps(index ? 2 : 4)
                        border.color: index ? Qt.lighter(Theme.accent, 1.4) : Theme.accent
                        opacity: tt > 0 ? 0.8 * (1 - tt) : 0
                    }
                }

                // Shards flying out
                Repeater {
                    model: 12
                    Rectangle {
                        required property int index
                        readonly property real angle: index * Math.PI / 6 + (index % 3) * 0.21
                        readonly property real dist: Theme.ps(140 + (index * 53) % 160)
                        x: Math.cos(angle) * dist * impact.t - width / 2
                        y: Math.sin(angle) * dist * impact.t - height / 2
                        width: Theme.ps(4 + index % 3 * 2)
                        height: Theme.ps(10 + index % 4 * 3)
                        radius: Theme.ps(2)
                        color: index % 2 ? Theme.accent : Qt.lighter(Theme.accent, 1.5)
                        rotation: angle * 57.3 + 90 + impact.t * (index % 2 ? 220 : -220)
                        opacity: 1 - impact.t
                    }
                }
            }
        }
    }
}

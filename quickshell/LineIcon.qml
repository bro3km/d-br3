import QtQuick
import QtQuick.Shapes

// Stroke icon (Lucide look: viewBox 24, stroke 2, round caps) by name.
// `level` selects the stage: wifi 0-4 (0 = none, dimmed), vol 0-2, brightness 0-2,
// battery 0-100 (percent number in an outlined battery body; `charging` adds a bolt next to the pole).
Item {
    id: root

    property string name
    property int level: 0
    // Wi-Fi signal 0..1 (sets the stage 1-4 itself); -1 or NaN = use `level`
    property var strength: -1
    property bool charging: false
    property color color: Theme.foreground
    property real size: Theme.popupFontSize + 2

    readonly property color dim: Qt.alpha(color, 0.3)
    readonly property bool battery: name === "battery"
    readonly property real unit: size / 24
    // Battery in px at size 16 (scaled with size): body 13 px high, frame 1 px, pole 1.5x5 px,
    // body width fits "100" with 1.5 px air on each side; the bolt sits right of the pole
    readonly property real px: size / 16
    readonly property int digitPx: Math.round(10.5 * px)
    readonly property real bodyW: digits.advanceWidth + 5 * px
    readonly property real bodyH: 13 * px
    readonly property real boltX: (bodyW + 2.5 * px) / unit
    // Battery percentage clamped to 0-100
    readonly property int percent: Math.max(0, Math.min(100, level))
    readonly property int stage: name === "wifi" && Number.isFinite(strength) && strength >= 0
        ? Math.min(4, Math.floor(strength * 4) + 1) : level
    readonly property var segs: build(name, stage, charging, boltX)

    implicitWidth: battery ? bodyW + 1.5 * px + (charging ? 2.5 * px + 9.5 * unit : 0) : size
    implicitHeight: size

    // Segment modes: "on" stroke, "dim" dimmed stroke, "fill" filled, "fillDim" dimmed fill
    function build(n, l, chg, bx) {
        const on = (c) => c ? "on" : "dim";
        switch (n) {
        case "wifi": return [
            { d: "M12 20h.01", m: on(l >= 1) },
            { d: "M8.5 16.4a5 5 0 0 1 7 0", m: on(l >= 2) },
            { d: "M5 12.9a10 10 0 0 1 14 0", m: on(l >= 3) },
            { d: "M2 8.8a15 15 0 0 1 20 0", m: on(l >= 4) }];
        case "wifiNone": return [
            { d: "M12 20h.01M8.5 16.4a5 5 0 0 1 7 0M5 12.9a10 10 0 0 1 14 0M2 8.8a15 15 0 0 1 20 0", m: "dim" },
            { d: "M3 3l18 18", m: "on" }];
        case "wifiOff": return [{ d: "M12 20h.01M8.5 16.4a5 5 0 0 1 7 0M5 12.9a10 10 0 0 1 5.2-2.7M19 12.9a10 10 0 0 0-2-1.5M2 8.8a15 15 0 0 1 4.2-2.6M22 8.8a15 15 0 0 0-11.3-3.8M2 2l20 20", m: "on" }];
        case "ethernet": return [{ d: "M4 4h16v10h-4v5H8v-5H4zM9 8v3M12 8v3M15 8v3", m: "on" }];
        case "vol": return [
            { d: "M11 5 6 9H2v6h4l5 4z", m: "on" },
            { d: l === 0 ? "M15.5 10a3 3 0 0 1 0 4" : "M15.5 8.5a5 5 0 0 1 0 7", m: "on" },
            { d: "M18.5 5.5a9 9 0 0 1 0 13", m: l >= 2 ? "on" : "none" }];
        case "volMute": return [
            { d: "M11 5 6 9H2v6h4l5 4z", m: "on" },
            { d: "M16 9l6 6M22 9l-6 6", m: "on" }];
        case "brightness": return [
            { d: l === 0 ? "M15 12a3 3 0 1 1-6 0 3 3 0 0 1 6 0z" : "M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0z", m: "on" },
            { d: "M12 2v2M12 20v2M2 12h2M20 12h2", m: on(l >= 1) },
            { d: "M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M6.3 17.7l-1.4 1.4M19.1 4.9l-1.4 1.4", m: l >= 2 ? "on" : "none" }];
        // Body and percentage are items below; only the bolt next to the pole is a path (starts at x = bx)
        case "battery": return chg ? [{ d: `M${bx + 6} 4.5 ${bx + 0.5} 12.8H${bx + 5}l-1 6.7 5.5-8.3H${bx + 5}z`, m: "fill" }] : [];
        case "power": return [{ d: "M12 2v10M18.4 6.6a9 9 0 1 1-12.8 0", m: "on" }];
        case "sleep": return [{ d: "M20 12.5A9 9 0 1 1 11.5 4a6 6 0 0 0 8.5 8.5z", m: "on" }];
        // Stay awake (StayAwake.qml): cup with steam
        case "coffee": return [{ d: "M6 2v2M10 2v2M14 2v2M16 8a1 1 0 0 1 1 1v8a4 4 0 0 1-4 4H7a4 4 0 0 1-4-4V9a1 1 0 0 1 1-1h14a4 4 0 1 1 0 8h-1", m: "on" }];
        case "restart":
        case "refresh": return [{ d: "M21 12a9 9 0 1 1-9-9c2.5 0 4.9 1 6.7 2.7L21 8M21 3v5h-5", m: "on" }];
        case "lock": return [{ d: "M5 11h14a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2zM7 11V7a5 5 0 0 1 10 0v4", m: "on" }];
        case "keyboard": return [{ d: "M4 4h16a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2zM6 8h.01M10 8h.01M14 8h.01M18 8h.01M8 12h.01M12 12h.01M16 12h.01M7 16h10", m: "on" }];
        case "chevronLeft": return [{ d: "m15 18-6-6 6-6", m: "on" }];
        case "chevronRight": return [{ d: "m9 18 6-6-6-6", m: "on" }];
        case "prev": return [{ d: "M18 4 8 12l10 8zM5 5v14", m: "on" }];
        case "next": return [{ d: "M6 4l10 8-10 8zM19 5v14", m: "on" }];
        case "play": return [{ d: "M6 3l14 9-14 9z", m: "on" }];
        case "pause": return [{ d: "M7 4h3v16H7zM14 4h3v16h-3z", m: "on" }];
        case "music": return [{ d: "M9 18V5l12-2v13M9 18a3 3 0 1 1-6 0 3 3 0 0 1 6 0zM21 16a3 3 0 1 1-6 0 3 3 0 0 1 6 0z", m: "on" }];
        case "image": return [{ d: "M5 3h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2zM11 9a2 2 0 1 1-4 0 2 2 0 0 1 4 0zM21 15l-3.1-3.1a2 2 0 0 0-2.8 0L6 21", m: "on" }];
        case "headphones": return [{ d: "M3 14h3a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-7a9 9 0 0 1 18 0v7a2 2 0 0 1-2 2h-1a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2h3", m: "on" }];
        case "close": return [{ d: "M18 6 6 18M6 6l12 12", m: "on" }];
        case "check": return [{ d: "M20 6 9 17l-5-5", m: "on" }];
        case "bluetooth": return [{ d: "m7 7 10 10-5 5V2l5 5L7 17", m: "on" }];
        case "bluetoothOff": return [{ d: "M17 17l-5 5V12l-5 5M2 2l20 20M14.5 9.5 17 7l-5-5v4.5", m: "on" }];
        case "bluetoothConnected": return [{ d: "m7 7 10 10-5 5V2l5 5L7 17M19 12h3M2 12h3", m: "on" }];
        case "speaker": return [{ d: "M6 3h12a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2zM16 15a4 4 0 1 1-8 0 4 4 0 0 1 8 0zM12 6h.01", m: "on" }];
        case "shuffle": return [{ d: "M2 18h1.4c1.3 0 2.5-.6 3.3-1.7l6.1-8.6c.7-1.1 2-1.7 3.3-1.7H22M18 2l4 4-4 4M2 6h1.9c1.5 0 2.9.9 3.6 2.2M22 18h-5.9c-1.3 0-2.6-.7-3.3-1.8l-.5-.8M18 14l4 4-4 4", m: "on" }];
        case "search": return [{ d: "M21 21l-4.3-4.3M19 11a8 8 0 1 1-16 0 8 8 0 0 1 16 0z", m: "on" }];
        case "powerSaver": return [{ d: "M11 20A7 7 0 0 1 9.8 6.1C15.5 5 17 4.5 19 2c1 2 2 4.2 2 8 0 5.5-4.8 10-10 10zM2 21c0-3 1.9-5.4 5.1-6C9.5 14.5 12 13 13 12", m: "on" }];
        case "balanced": return [{ d: "M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0zM12 3v18", m: "on" }];
        case "performance": return [{ d: "M4 14a1 1 0 0 1-.8-1.6l9.9-10.2a.5.5 0 0 1 .9.5l-1.9 6A1 1 0 0 0 13 10h7a1 1 0 0 1 .8 1.6l-9.9 10.2a.5.5 0 0 1-.9-.5l1.9-6A1 1 0 0 0 11 14z", m: "on" }];
        case "phone": return [{ d: "M7 2h10a2 2 0 0 1 2 2v16a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2zM12 18h.01", m: "on" }];
        // Phone with a list next to it (phone panel "Open full")
        case "phoneFull": return [{ d: "M4 2h4a2 2 0 0 1 2 2v16a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2zM14 6h8M14 12h8M14 18h8", m: "on" }];
        case "bell": return [{ d: "M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9M10 21h4", m: "on" }];
        case "bellOff": return [
            { d: "M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9M10 21h4", m: "on" },
            { d: "M3 3l18 18", m: "on" }];
        case "upload": return [{ d: "M12 16V4M6 10l6-6 6 6M4 20h16", m: "on" }];
        case "clipboard": return [{ d: "M8 4h8a1 1 0 0 1 1 1v2a1 1 0 0 1-1 1H8a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1zM7 6H5v15h14V6h-2", m: "on" }];
        case "ping": return [{ d: "M15 12a3 3 0 1 1-6 0 3 3 0 0 1 6 0zM20 12a8 8 0 1 1-16 0 8 8 0 0 1 16 0z", m: "on" }];
        case "send": return [{ d: "M5 12h14M13 6l6 6-6 6", m: "on" }];
        case "playFill": return [{ d: "M7 4v16l13-8z", m: "fill" }];
        case "mouse": return [{ d: "M12 2a7 7 0 0 1 7 7v6a7 7 0 0 1-14 0V9a7 7 0 0 1 7-7zM12 6v4", m: "on" }];
        case "mic": return [{ d: "M12 2a3 3 0 0 0-3 3v7a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3zM19 10v2a7 7 0 0 1-14 0v-2M12 19v3", m: "on" }];
        case "micOff": return [{ d: "M2 2l20 20M18.9 13.2A7.1 7.1 0 0 0 19 12v-2M5 10v2a7 7 0 0 0 12 5M15 9.3V5a3 3 0 0 0-5.7-1.3M9 9v3a3 3 0 0 0 5.1 2.1M12 19v3", m: "on" }];
        case "laptop": return [{ d: "M18 5a2 2 0 0 1 2 2v8.5a2 2 0 0 0 .2.9l1.1 2.1a1 1 0 0 1-.9 1.5H3.6a1 1 0 0 1-.9-1.5l1.1-2.1a2 2 0 0 0 .2-.9V7a2 2 0 0 1 2-2zM20 16H4", m: "on" }];
        case "face": return [{ d: "M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0zM8 14s1.5 2 4 2 4-2 4-2M9 9h.01M15 9h.01", m: "on" }];
        case "charging": return [{ d: "M13 2 4 14h7l-1 8 9-12h-7z", m: "on" }];
        case "bar": return [{ d: "M5 4h14a2 2 0 0 1 2 2v2a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2zM7 17h10", m: "on" }];
        case "shell": return [{ d: "M4 17l6-6-6-6M12 19h8", m: "on" }];
        case "system": return [{ d: "M6 4h12a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2zM9 9h6v6H9zM9 2v2M15 2v2M9 20v2M15 20v2M2 9h2M2 15h2M20 9h2M20 15h2", m: "on" }];
        case "tools": return [{ d: "M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.8-3.8a6 6 0 0 1-7.9 7.9l-6.9 6.9a2.1 2.1 0 0 1-3-3l6.9-6.9a6 6 0 0 1 7.9-7.9z", m: "on" }];
        case "window": return [{ d: "M5 4h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2zM3 9h18", m: "on" }];
        case "column": return [{ d: "M5 4h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2zM12 4v16", m: "on" }];
        // Tiling layout: one window left, the right half split again
        case "layout": return [{ d: "M5 4h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2zM13 4v16M13 12h8", m: "on" }];
        case "workspace": return [{ d: "M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h6v6h-6z", m: "on" }];
        case "app": return [{ d: "M12 2l9 5v10l-9 5-9-5V7zM3 7l9 5 9-5M12 12v10", m: "on" }];
        }
        return [];
    }

    function modeOf(i) { return i < segs.length ? segs[i].m : "none" }
    function pathOf(i) { return i < segs.length ? segs[i].d : "M0 0" }
    function strokeOf(i) {
        const m = modeOf(i);
        return m === "on" ? color : m === "dim" ? dim : "transparent";
    }
    function fillOf(i) {
        const m = modeOf(i);
        return m === "fill" ? color : m === "fillDim" ? Qt.alpha(color, 0.35) : "transparent";
    }

    Shape {
        x: root.battery ? 0 : (root.width - root.size) / 2
        y: (root.height - root.size) / 2
        width: root.battery ? root.implicitWidth / root.unit : 24
        height: 24
        preferredRendererType: Shape.CurveRenderer
        transform: Scale {
            xScale: root.unit
            yScale: root.unit
        }

        ShapePath {
            strokeColor: root.strokeOf(0)
            strokeWidth: 2
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            fillColor: root.fillOf(0)
            PathSvg { path: root.pathOf(0) }
        }
        ShapePath {
            strokeColor: root.strokeOf(1)
            strokeWidth: 2
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            fillColor: root.fillOf(1)
            PathSvg { path: root.pathOf(1) }
        }
        ShapePath {
            strokeColor: root.strokeOf(2)
            strokeWidth: 2
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            fillColor: root.fillOf(2)
            PathSvg { path: root.pathOf(2) }
        }
        ShapePath {
            strokeColor: root.strokeOf(3)
            strokeWidth: 2
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            fillColor: root.fillOf(3)
            PathSvg { path: root.pathOf(3) }
        }
    }

    // Battery: framed body with a pole and the centred percentage (all in `color`, no fill).
    // Metrics of the widest number ("100") in the digit font: width of the body, and the
    // vertical offset that centres the digit height (not the line height)
    TextMetrics {
        id: digits
        text: "100"
        font.family: Theme.font
        font.pixelSize: root.digitPx
        font.weight: Font.Bold
        font.features: { "tnum": 1 }
    }
    FontMetrics {
        id: fm
        font: digits.font
    }

    Rectangle {
        id: body
        readonly property real digitY: (height - 2 * fm.ascent - 2 * digits.tightBoundingRect.y - digits.tightBoundingRect.height) / 2

        visible: root.battery
        y: (root.height - height) / 2
        width: root.bodyW
        height: root.bodyH
        radius: 3 * root.px
        color: "transparent"
        border.width: root.px
        border.color: root.color

        Text {
            x: (body.width - width) / 2
            y: body.digitY
            text: root.percent
            color: root.color
            font: digits.font
        }
    }

    // Pole
    Rectangle {
        visible: root.battery
        x: body.width
        y: (root.height - height) / 2
        width: 1.5 * root.px
        height: 5 * root.px
        radius: width / 2
        color: root.color
    }
}

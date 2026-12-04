// Standard animation for numbers (width, position, opacity …): same duration and curve everywhere
import QtQuick

NumberAnimation {
    duration: LockTheme.animFast
    easing.type: Easing.BezierSpline
    easing.bezierCurve: LockTheme.curve
}

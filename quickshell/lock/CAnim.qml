// Standard animation for colours
import QtQuick

ColorAnimation {
    duration: LockTheme.animFast
    easing.type: Easing.BezierSpline
    easing.bezierCurve: LockTheme.curve
}

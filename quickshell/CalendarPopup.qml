import Quickshell
import Quickshell.Wayland
import QtQuick

// Calendar, opens below the clock in the middle of the bar: month grid on the left
// (German, weeks start on Monday, always 6 weeks so the height stays), on the right the
// Google Calendar events of the selected day as a timeline (CalendarData.qml), one colour
// per calendar. Click on the month title jumps to today, the mouse wheel over the month
// browses months. The list scrolls when needed.
Scope {
    id: root

    property var screen
    property bool open: false

    readonly property var locale: Qt.locale("de_DE")
    readonly property var weekdays: ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]

    function hhmm(d) {
        return Qt.formatTime(d, "HH:mm");
    }

    // Start and end of an event as seen from the given day, for the time column
    function times(e, day) {
        if (e.allDay)
            return { start: "ganztägig", end: "" };
        const next = new Date(day.getFullYear(), day.getMonth(), day.getDate() + 1);
        const before = e.start < day, after = e.end > next;
        if (before && after)
            return { start: "ganztägig", end: "" };
        return {
            start: before ? "…" : hhmm(e.start),
            end: after ? "…" : e.end > e.start ? hhmm(e.end) : ""
        };
    }

    LazyLoader {
        active: root.open

        PanelWindow {
            id: win

            screen: root.screen
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-calendar"

            // Shown month and selected day; every open starts at today
            property int year: new Date().getFullYear()
            property int month: new Date().getMonth()
            property date selected: new Date(new Date().setHours(0, 0, 0, 0))
            // Browsing months clears the day selection until a day is clicked again
            property bool daySelected: true
            // Wheel steps of touchpads come in small pieces
            property real wheelSum: 0

            readonly property date today: new Date(clock.date.getFullYear(), clock.date.getMonth(), clock.date.getDate())
            readonly property string todayKey: CalendarData.dayKey(today)
            readonly property string selectedKey: daySelected ? CalendarData.dayKey(selected) : ""
            readonly property var dayEvents: daySelected ? (CalendarData.byDay[selectedKey] ?? []) : []
            // A day without events (or no selected day) shows the next events instead: from now,
            // from the selected day on, or without a selection from the shown month on when it lies ahead
            readonly property bool showUpcoming: dayEvents.length === 0
            readonly property var upcoming: {
                if (!showUpcoming)
                    return [];
                const monthStart = new Date(year, month, 1);
                const from = !daySelected ? (monthStart > clock.date ? monthStart : clock.date)
                    : selectedKey === todayKey ? clock.date : selected;
                return CalendarData.upcoming(from, 5);
            }

            // Always 6 weeks, so the popup doesn't change its height between months
            readonly property var cells: {
                const offset = (new Date(year, month, 1).getDay() + 6) % 7;
                const list = [];
                for (let i = 0; i < 42; i++) {
                    const d = new Date(year, month, 1 - offset + i);
                    const key = CalendarData.dayKey(d);
                    const calendars = [...new Set((CalendarData.byDay[key] ?? []).map(e => e.calendar))].sort((a, b) => a - b).slice(0, 3);
                    list.push({ date: d, key: key, inMonth: d.getMonth() === month, weekend: i % 7 >= 5, calendars: calendars });
                }
                return list;
            }

            function showMonth(y, m) {
                const d = new Date(y, m, 1);
                year = d.getFullYear();
                month = d.getMonth();
            }

            function select(d) {
                selected = d;
                daySelected = true;
                showMonth(d.getFullYear(), d.getMonth());
            }

            // Arrows and mouse wheel: other month, no selected day
            function browse(delta) {
                daySelected = false;
                showMonth(year, month + delta);
            }

            Component.onCompleted: {
                CalendarData.viewers++;
                CalendarData.refresh(false);
            }
            Component.onDestruction: CalendarData.viewers--

            SystemClock {
                id: clock
                precision: SystemClock.Minutes
            }

            // Click outside the calendar (also on the bar) closes it
            MouseArea {
                anchors.fill: parent
                onClicked: root.open = false
            }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: root.open = false
            }

            Rectangle {
                id: panel
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.topMargin: Theme.barHeight + 6
                width: Theme.ps(550)
                height: content.implicitHeight + 30
                radius: Theme.radius
                color: "#000000"
                clip: true

                opacity: 0
                scale: 0.96
                transformOrigin: Item.Top
                Component.onCompleted: { opacity = 1; scale = 1 }
                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                // Swallow clicks so they don't close the calendar
                MouseArea { anchors.fill: parent }

                Column {
                    id: content
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 15
                    spacing: 10

                    // Fixed column widths: month 214, events the rest
                    Row {
                        spacing: 15

                        // ------------------------------------------------ Month
                        Column {
                            id: monthView
                            width: Theme.ps(252)
                            spacing: 2

                            Item {
                                width: parent.width
                                height: Theme.ps(34)

                                // Month title; a click jumps back to today
                                Pill {
                                    anchors.left: parent.left
                                    anchors.leftMargin: -5
                                    anchors.verticalCenter: parent.verticalCenter
                                    implicitHeight: Theme.ps(32)
                                    padding: 5
                                    onClicked: win.select(win.today)

                                    Label {
                                        text: new Date(win.year, win.month, 1).toLocaleDateString(root.locale, "MMMM yyyy")
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                    }
                                    LineIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: CalendarData.loading
                                        name: "refresh"
                                        color: Theme.dimmed
                                        size: 10

                                        RotationAnimation on rotation {
                                            running: CalendarData.loading
                                            loops: Animation.Infinite
                                            from: 0
                                            to: 360
                                            duration: 1200
                                        }
                                    }
                                }
                                Row {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter

                                    RoundButton {
                                        implicitWidth: Theme.ps(30)
                                        implicitHeight: Theme.ps(30)
                                        icon: "chevronLeft"
                                        onClicked: win.browse(-1)
                                    }
                                    RoundButton {
                                        implicitWidth: Theme.ps(30)
                                        implicitHeight: Theme.ps(30)
                                        icon: "chevronRight"
                                        onClicked: win.browse(1)
                                    }
                                }
                            }

                            Grid {
                                id: grid
                                columns: 7
                                readonly property real cellWidth: monthView.width / 7

                                Repeater {
                                    model: root.weekdays

                                    Label {
                                        required property string modelData
                                        width: grid.cellWidth
                                        height: Theme.ps(22)
                                        anchors.verticalCenter: undefined
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: modelData
                                        color: Theme.dimmed
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                    }
                                }

                                Repeater {
                                    model: win.cells

                                    Item {
                                        id: cell

                                        required property var modelData
                                        readonly property bool isToday: modelData.key === win.todayKey
                                        readonly property bool isSelected: modelData.key === win.selectedKey

                                        width: grid.cellWidth
                                        height: Theme.ps(37)

                                        // Round marker: today filled with the accent colour, selected day as ring
                                        Rectangle {
                                            id: marker
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            y: 1
                                            width: Theme.ps(28)
                                            height: Theme.ps(28)
                                            radius: height / 2
                                            color: cell.isToday ? Theme.accent
                                                : dayMouse.containsMouse ? Theme.hover
                                                : "transparent"
                                            border.width: cell.isSelected && !cell.isToday ? 1.5 : 0
                                            border.color: Theme.foreground
                                            Behavior on color { ColorAnimation { duration: 150 } }

                                            Label {
                                                anchors.centerIn: parent
                                                anchors.verticalCenter: undefined
                                                text: cell.modelData.date.getDate()
                                                color: cell.isToday ? Theme.accentFg : Theme.foreground
                                                opacity: cell.isToday ? 1 : !cell.modelData.inMonth ? 0.25 : cell.modelData.weekend ? 0.6 : 1
                                                font.pixelSize: 11
                                                font.weight: cell.isToday ? Font.Bold : Font.Normal
                                            }
                                        }

                                        // One dot per calendar with events on that day, below the marker
                                        Row {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            anchors.top: marker.bottom
                                            anchors.topMargin: 2
                                            spacing: 3
                                            opacity: cell.modelData.inMonth ? 1 : 0.4

                                            Repeater {
                                                model: cell.modelData.calendars

                                                Rectangle {
                                                    required property int modelData
                                                    width: 4
                                                    height: 4
                                                    radius: 2
                                                    color: CalendarData.color(modelData)
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: dayMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: win.select(cell.modelData.date)
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            width: 1
                            height: monthView.height
                            color: Theme.line
                        }

                        // ------------------------------------------------ Timeline of the selected day
                        Column {
                            id: events
                            width: panel.width - 30 - monthView.width - 1 - 30
                            height: monthView.height
                            spacing: 6

                            // The selected day (month and year stand above the grid), or
                            // "Demnächst" when that day has no events
                            Label {
                                id: dayTitle
                                width: parent.width
                                height: Theme.ps(34)
                                anchors.verticalCenter: undefined
                                verticalAlignment: Text.AlignVCenter
                                text: win.showUpcoming ? "Demnächst" : win.selected.toLocaleDateString(root.locale, "dddd, d.")
                                elide: Text.ElideRight
                                font.pixelSize: 13
                                font.weight: Font.Bold
                            }

                            Label {
                                id: noEvents
                                visible: win.showUpcoming && win.upcoming.length === 0
                                anchors.verticalCenter: undefined
                                text: "Keine Termine"
                                color: Theme.dimmed
                            }

                            // Fills the rest of the column and scrolls when needed
                            Flickable {
                                width: parent.width
                                height: parent.height - dayTitle.height - parent.spacing
                                    - (noEvents.visible ? noEvents.height + parent.spacing : 0)
                                contentHeight: timeline.implicitHeight
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds

                                Column {
                                    id: timeline
                                    width: parent.width
                                    topPadding: 3

                                    Repeater {
                                        id: list
                                        model: win.showUpcoming ? win.upcoming : win.dayEvents

                                        // Time on the left, dot on the vertical line, title and location on the right
                                        Item {
                                            id: entry

                                            required property var modelData
                                            required property int index
                                            readonly property var time: win.showUpcoming
                                                ? { start: modelData.start.toLocaleDateString(root.locale, "d. MMM"),
                                                    end: modelData.allDay ? "ganztägig" : root.hhmm(modelData.start) }
                                                : root.times(modelData, win.selected)

                                            width: timeline.width
                                            height: Math.max(texts.implicitHeight, timeTexts.implicitHeight) + 12

                                            Column {
                                                id: timeTexts
                                                width: Theme.ps(54)
                                                spacing: 1

                                                Label {
                                                    width: parent.width
                                                    anchors.verticalCenter: undefined
                                                    text: entry.time.start
                                                    font.pixelSize: entry.time.start.length > 5 ? 10 : 11
                                                    font.features: { "tnum": 1 }
                                                    elide: Text.ElideRight
                                                }
                                                Label {
                                                    width: parent.width
                                                    visible: text !== ""
                                                    anchors.verticalCenter: undefined
                                                    text: entry.time.end
                                                    color: Theme.dimmed
                                                    font.pixelSize: 10
                                                    font.features: { "tnum": 1 }
                                                }
                                            }

                                            // The line runs through all entries: from the first dot to the last
                                            Rectangle {
                                                x: 54
                                                y: entry.index === 0 ? 7 : 0
                                                width: 2
                                                height: entry.index === list.count - 1 ? 7 - y : parent.height - y
                                                color: Theme.line
                                            }
                                            Rectangle {
                                                x: 50
                                                y: 2
                                                width: 10
                                                height: 10
                                                radius: 5
                                                color: CalendarData.color(entry.modelData.calendar)
                                                border.width: 2
                                                border.color: "#000000"
                                            }

                                            Column {
                                                id: texts
                                                x: 68
                                                width: parent.width - x
                                                spacing: 1

                                                Label {
                                                    width: parent.width
                                                    anchors.verticalCenter: undefined
                                                    text: entry.modelData.title
                                                    textFormat: Text.PlainText
                                                    wrapMode: Text.Wrap
                                                    maximumLineCount: 2
                                                    elide: Text.ElideRight
                                                }
                                                Label {
                                                    width: parent.width
                                                    visible: text !== ""
                                                    anchors.verticalCenter: undefined
                                                    text: entry.modelData.location
                                                    textFormat: Text.PlainText
                                                    elide: Text.ElideRight
                                                    maximumLineCount: 1
                                                    color: Theme.dimmed
                                                    font.pixelSize: 10
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ------------------------------------------------ Setup hint and errors
                    Rectangle {
                        visible: !CalendarData.configured
                        width: parent.width
                        height: hint.implicitHeight + 20
                        radius: Theme.radius
                        color: Qt.rgba(1, 1, 1, 0.05)

                        Column {
                            id: hint
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: 12
                            spacing: 5

                            Label {
                                width: parent.width
                                anchors.verticalCenter: undefined
                                text: "Google Kalender nicht eingerichtet. Geheime iCal-Adresse speichern mit (weitere Kalender mit 2, 3, …):"
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap
                                color: Theme.dimmed
                                font.pixelSize: 10
                            }
                            // Selectable, to copy it into a terminal
                            TextEdit {
                                width: parent.width
                                readOnly: true
                                selectByMouse: true
                                textFormat: TextEdit.PlainText
                                wrapMode: TextEdit.WrapAnywhere
                                text: 'secret-tool store --label="Google Kalender 1" service d-br3-gcal calendar 1'
                                color: Theme.foreground
                                selectionColor: Theme.accent
                                selectedTextColor: Theme.accentFg
                                font.family: Theme.iconFont
                                font.pixelSize: 10
                            }
                        }
                    }

                    Label {
                        visible: CalendarData.configured && CalendarData.error !== ""
                        width: parent.width
                        anchors.verticalCenter: undefined
                        text: "Aktualisierung fehlgeschlagen: " + CalendarData.error
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: Theme.critical
                        font.pixelSize: 10
                    }
                }

                // Mouse wheel over the month browses months; clicks go through
                MouseArea {
                    x: content.x + monthView.x
                    y: content.y + monthView.y
                    width: monthView.width
                    height: monthView.height
                    acceptedButtons: Qt.NoButton
                    onWheel: w => {
                        win.wheelSum += w.angleDelta.y;
                        if (Math.abs(win.wheelSum) >= 120) {
                            win.browse(win.wheelSum > 0 ? -1 : 1);
                            win.wheelSum = 0;
                        }
                    }
                }
            }
        }
    }
}

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: view
    required property QtObject controller
    required property QtObject preferences
    required property bool automaticPrintAvailable
    required property var tones
    required property color warningColor
    required property string localeName
    property string firstDate: controller.todayIso
    property string lastDate: controller.todayIso
    property bool choosingStart: true
    property var result: ({})
    property string scheduleError: ""
    property bool scheduleSaved: false
    signal printSent(string message)

    readonly property string first: period.checked ? firstDate : ""
    readonly property string last: period.checked ? lastDate : ""
    readonly property bool validRange: !period.checked || firstDate <= lastDate

    onVisibleChanged: {
        if (visible) {
            today.checked = true
            firstDate = controller.todayIso
            lastDate = controller.todayIso
            result = ({})
            const hour = preferences.dailyPrintTime
            dailyPrintEnabled.checked = Boolean(hour)
            dailyPrintTime.text = hour || "18:00"
            clearScheduleFeedback()
            printViewport.contentY = 0
        }
    }

    function clearScheduleFeedback() {
        scheduleError = ""
        scheduleSaved = false
    }

    function saveSchedule() {
        const time = dailyPrintTime.text.trim()
        scheduleError = dailyPrintEnabled.checked && !time
                        ? qsTr("Въведи валиден час за печат.")
                        : preferences.setDailyPrintTime(dailyPrintEnabled.checked ? time : "")
        scheduleSaved = !scheduleError
    }

    function chooseDate(start) {
        choosingStart = start
        calendar.open()
    }

    function displayDate(iso) {
        return iso.split("-").reverse().join(".")
    }

    component PrintAction: Button {
        id: button
        property bool primary: false
        padding: 9
        leftPadding: 13
        rightPadding: 13
        contentItem: Label {
            text: button.text
            color: button.primary && button.enabled ? view.tones.onAccent : view.tones.text
            font.weight: button.primary ? Font.DemiBold : Font.Normal
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            opacity: button.enabled ? 1 : 0.55
        }
        background: Rectangle {
            radius: 10
            color: button.primary && button.enabled ? view.tones.selection
                                                    : button.hovered ? view.tones.hover : view.tones.surface
            border.color: button.visualFocus ? view.tones.accent : view.tones.line
        }
    }

    Flickable {
        id: printViewport
        anchors.fill: parent
        contentWidth: width
        contentHeight: dailyPrintCard.y + dailyPrintCard.height + 16
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        readonly property real cardWidth: Math.min(560, Math.max(0, width - 32))

        Rectangle {
            id: manualPrintCard
            objectName: "manualPrintCard"
            anchors.top: parent.top
            anchors.topMargin: 28
            anchors.horizontalCenter: parent.horizontalCenter
            width: printViewport.cardWidth
            implicitHeight: controls.implicitHeight + 40
            radius: 16
            color: view.tones.surface
            border.color: view.tones.line

            ColumnLayout {
                id: controls
                anchors.fill: parent
                anchors.margins: 20
                spacing: 14

                Label {
                    text: qsTr("Печат на операции")
                    color: view.tones.text
                    font.pixelSize: 21
                    font.weight: Font.DemiBold
                }
                RowLayout {
                    ButtonGroup { id: rangeMode }
                    RadioButton {
                        id: today
                        objectName: "printTodayOption"
                        text: qsTr("Днес")
                        checked: true
                        ButtonGroup.group: rangeMode
                        onClicked: view.result = ({})
                    }
                    RadioButton {
                        id: period
                        objectName: "printPeriodOption"
                        text: qsTr("От–до")
                        ButtonGroup.group: rangeMode
                        onClicked: view.result = ({})
                    }
                }
                RowLayout {
                    visible: period.checked
                    spacing: 8
                    Label { text: qsTr("От"); color: view.tones.muted }
                    PrintAction {
                        id: firstButton
                        objectName: "printFirstDate"
                        text: view.displayDate(view.firstDate)
                        Accessible.name: qsTr("Начална дата ") + text
                        onClicked: view.chooseDate(true)
                    }
                    Label { text: qsTr("До"); color: view.tones.muted }
                    PrintAction {
                        id: lastButton
                        objectName: "printLastDate"
                        text: view.displayDate(view.lastDate)
                        Accessible.name: qsTr("Крайна дата ") + text
                        onClicked: view.chooseDate(false)
                    }
                }
                Label {
                    objectName: "printFeedback"
                    Layout.fillWidth: true
                    visible: text !== ""
                    wrapMode: Text.WordWrap
                    text: !view.validRange ? qsTr("Началната дата трябва да е преди или на крайната дата.")
                                           : (view.result.message || "")
                    color: view.validRange && view.result.ok ? view.tones.muted : view.warningColor
                }
                PrintAction {
                    objectName: "printOperationsButton"
                    Layout.alignment: Qt.AlignRight
                    text: qsTr("Печат…")
                    primary: true
                    enabled: view.validRange
                    onClicked: {
                        const outcome = view.controller.printOperations(view.first, view.last)
                        view.result = outcome
                        if (outcome.printed)
                            view.printSent(outcome.message)
                    }
                }
            }
        }

        Rectangle {
            id: dailyPrintCard
            objectName: "dailyPrintCard"
            anchors.top: manualPrintCard.bottom
            anchors.topMargin: 12
            anchors.horizontalCenter: parent.horizontalCenter
            width: printViewport.cardWidth
            implicitHeight: schedule.implicitHeight + 40
            radius: manualPrintCard.radius
            color: view.tones.surface
            border.color: view.tones.line

            ColumnLayout {
                id: schedule
                anchors.fill: parent
                anchors.margins: 20
                spacing: 10

                Label {
                    text: qsTr("Автоматичен печат")
                    color: view.tones.text
                    font.pixelSize: 21
                    font.weight: Font.DemiBold
                }
                CheckBox {
                    id: dailyPrintEnabled
                    objectName: "dailyPrintEnabled"
                    text: qsTr("Печат всеки ден")
                    enabled: view.automaticPrintAvailable
                    onToggled: view.clearScheduleFeedback()
                }
                RowLayout {
                    Layout.fillWidth: true
                    enabled: view.automaticPrintAvailable && dailyPrintEnabled.checked
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Час (24-часов формат)")
                        color: view.tones.text
                    }
                    RoundedField {
                        id: dailyPrintTime
                        objectName: "dailyPrintTime"
                        Layout.preferredWidth: 78
                        maximumLength: 5
                        placeholderText: "18:00"
                        Accessible.name: qsTr("Час (24-часов формат)")
                        horizontalAlignment: TextInput.AlignHCenter
                        color: view.tones.text
                        focusBorder: view.tones.accent
                        onTextEdited: view.clearScheduleFeedback()
                        onAccepted: view.saveSchedule()
                    }
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: view.automaticPrintAvailable
                          ? qsTr("Използва принтера по подразбиране. В 00:00 печата току-що приключилия ден.")
                          : qsTr("Автоматичният печат е изключен в тестовата база.")
                    color: view.tones.muted
                }
                Label {
                    Layout.fillWidth: true
                    visible: text !== ""
                    wrapMode: Text.Wrap
                    text: view.automaticPrintAvailable ? (view.preferences?.dailyPrintStatus || "") : ""
                    color: view.tones.muted
                }
                RowLayout {
                    Layout.fillWidth: true
                    Label {
                        Layout.fillWidth: true
                        visible: text !== ""
                        wrapMode: Text.Wrap
                        text: view.scheduleError || (view.scheduleSaved ? qsTr("Настройката е запазена.") : "")
                        color: view.scheduleError ? view.warningColor : view.tones.muted
                    }
                    Item { Layout.fillWidth: true; visible: !view.scheduleError && !view.scheduleSaved }
                    PrintAction {
                        objectName: "saveDailyPrintSchedule"
                        primary: true
                        enabled: view.automaticPrintAvailable
                        text: qsTr("Запази")
                        onClicked: view.saveSchedule()
                    }
                }
            }
        }
    }

    CalendarPicker {
        localeName: view.localeName
        id: calendar
        parent: view.choosingStart ? firstButton : lastButton
        controller: view.controller
        selectedIso: view.choosingStart ? view.firstDate : view.lastDate
        todayIso: view.controller.todayIso
        earliestIso: view.controller.periodStartIso
        tones: view.tones
        onDateChosen: iso => {
            if (view.choosingStart)
                view.firstDate = iso
            else
                view.lastDate = iso
            view.result = ({})
            close()
            parent.forceActiveFocus()
        }
    }
}

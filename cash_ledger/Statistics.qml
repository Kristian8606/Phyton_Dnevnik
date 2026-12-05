import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: view
    objectName: "statisticsScreen"
    required property QtObject controller
    required property string localeName
    required property bool dark
    required property var tones
    readonly property int todayYear: controller ? Number(controller.todayIso.slice(0, 4)) : 2026
    readonly property int todayMonth: controller ? Number(controller.todayIso.slice(5, 7)) - 1 : 0
    property int selectedYear: todayYear
    property int selectedMonth: todayMonth
    property var report: ({})
    readonly property var months: report.months || []
    readonly property string grams: qsTr("г")
    readonly property color oldGold: dark ? "#e5aa66" : "#b87635"
    readonly property color newGold: dark ? "#f2cb87" : "#dcb26e"
    readonly property color oldSilver: dark ? "#8cb9e6" : "#537faa"
    readonly property color newSilver: dark ? "#bfd4eb" : "#a3b9d1"
    readonly property color electronics: dark ? "#8fcbba" : "#4b8a7b"
    readonly property color totalWeight: dark ? "#c4abf5" : "#795caa"
    readonly property color dailyAverage: dark ? "#81cfc2" : "#3e897c"
    readonly property real extraPlotHeight: width >= 992 ? Math.min(160, Math.max(0, (scroll.availableHeight - 360) / 2)) : 0

    component YearStep: Rectangle {
        required property string symbol
        width: 26
        height: yearInput.height
        radius: 8
        Label {
            anchors.centerIn: parent
            text: parent.symbol
            color: view.tones.accent
            opacity: parent.enabled ? 1 : 0.4
        }
    }

    function reload() {
        if (!controller || !visible)
            return
        report = controller.salesStatistics(selectedYear)
        if (report.ok && selectedYear < report.firstYear) {
            selectedYear = report.firstYear
            report = controller.salesStatistics(selectedYear)
        }
    }

    onVisibleChanged: reload()
    onLocaleNameChanged: reload()
    Component.onCompleted: reload()

    Connections {
        target: view.controller
        function onChanged() { view.reload() }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Label {
                text: qsTr("Статистика")
                color: view.tones.ink
                font.pixelSize: 23
                font.weight: Font.DemiBold
            }
            Item { Layout.fillWidth: true }
            Label {
                text: qsTr("Година")
                color: view.tones.muted
            }
            SpinBox {
                id: yearInput
                objectName: "statisticsYear"
                Layout.preferredWidth: 111
                Layout.preferredHeight: 35
                from: view.report.firstYear || view.todayYear
                to: view.todayYear
                value: Math.max(from, Math.min(to, view.selectedYear))
                textFromValue: value => String(value)
                Accessible.name: qsTr("Година")
                down.indicator: YearStep {
                    symbol: "−"
                    color: yearInput.down.pressed ? view.tones.selected : "transparent"
                }
                up.indicator: YearStep {
                    x: yearInput.width - width
                    symbol: "+"
                    color: yearInput.up.pressed ? view.tones.selected : "transparent"
                }
                onValueModified: {
                    view.selectedYear = value
                    if (value === view.todayYear && view.selectedMonth > view.todayMonth)
                        view.selectedMonth = view.todayMonth
                    view.reload()
                }
                background: Rectangle {
                    radius: 10
                    color: view.tones.paper
                    border.color: yearInput.activeFocus ? view.tones.accent : view.tones.line
                }
            }
        }

        Label {
            visible: Boolean(view.report.ok && view.report.partial)
            text: qsTr("* Месеци с непълни данни от по-стари ревизии.")
            color: view.tones.muted
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }
        Label {
            visible: Boolean(view.report.message)
            text: view.report.message || ""
            color: view.tones.warning
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        ScrollView {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: availableWidth
            clip: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            ScrollBar.vertical.policy: ScrollBar.AsNeeded

            ColumnLayout {
                width: scroll.availableWidth
                spacing: 10
                SalesChart {
                    Layout.fillWidth: true
                    objectName: "statisticsOverview"
                    overview: true
                    extraPlotHeight: view.extraPlotHeight
                    heading: qsTr("Обща месечна печалба")
                    unit: "€"
                    secondaryUnit: qsTr("€/ден")
                    localeName: view.localeName
                    months: view.months
                    selectedMonth: view.selectedMonth
                    tones: view.tones
                    series: [
                        {key: "total", color: view.tones.accent, label: qsTr("Общо")},
                        {key: "dailyAverage", secondary: true, color: view.dailyAverage, label: qsTr("Средно на ден")}
                    ]
                    onMonthChosen: index => view.selectedMonth = index
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: width >= 960 ? 3 : (width >= 630 ? 2 : 1)
                    uniformCellWidths: true
                    rowSpacing: 10
                    columnSpacing: 10

                    SalesChart {
                        Layout.fillWidth: true
                        objectName: "statisticsGold"
                        heading: qsTr("Злато")
                        extraPlotHeight: view.extraPlotHeight
                        unit: "€"
                        secondaryUnit: view.grams
                        localeName: view.localeName
                        months: view.months
                        selectedMonth: view.selectedMonth
                        tones: view.tones
                        series: [
                            {key: "gold", color: view.oldGold, label: qsTr("Старо")},
                            {key: "newGold", color: view.newGold, label: qsTr("Ново")},
                            {key: "totalGold", measure: "weight", secondary: true, color: view.totalWeight, label: qsTr("Грамаж")}
                        ]
                        onMonthChosen: index => view.selectedMonth = index
                    }
                    SalesChart {
                        Layout.fillWidth: true
                        objectName: "statisticsSilver"
                        heading: qsTr("Сребро")
                        extraPlotHeight: view.extraPlotHeight
                        unit: "€"
                        secondaryUnit: view.grams
                        localeName: view.localeName
                        months: view.months
                        selectedMonth: view.selectedMonth
                        tones: view.tones
                        series: [
                            {key: "silver", color: view.oldSilver, label: qsTr("Старо")},
                            {key: "newSilver", color: view.newSilver, label: qsTr("Ново")},
                            {key: "totalSilver", measure: "weight", secondary: true, color: view.totalWeight, label: qsTr("Грамаж")}
                        ]
                        onMonthChosen: index => view.selectedMonth = index
                    }
                    SalesChart {
                        Layout.fillWidth: true
                        objectName: "statisticsElectronics"
                        heading: qsTr("Техника и GSM-и")
                        extraPlotHeight: view.extraPlotHeight
                        unit: "€"
                        localeName: view.localeName
                        months: view.months
                        selectedMonth: view.selectedMonth
                        tones: view.tones
                        series: [{key: "other", color: view.electronics, label: view.months[view.selectedMonth]?.name || ""}]
                        onMonthChosen: index => view.selectedMonth = index
                    }
                }
            }
        }
    }
}

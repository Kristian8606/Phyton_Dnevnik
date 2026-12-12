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
    property int selectedYear: todayYear
    property int selectedPeriod: 0
    property int pageStart: 0
    property var report: ({})
    readonly property var allPeriods: report.periods || []
    readonly property var periods: allPeriods.slice(pageStart, pageStart + 12)
    readonly property int lastPage: Math.max(0, allPeriods.length - 12)
    readonly property string grams: qsTr("г")
    readonly property color oldGold: dark ? "#e5aa66" : "#b87635"
    readonly property color newGold: dark ? "#f2cb87" : "#dcb26e"
    readonly property color oldSilver: dark ? "#8cb9e6" : "#537faa"
    readonly property color newSilver: dark ? "#bfd4eb" : "#a3b9d1"
    readonly property color electronics: dark ? "#8fcbba" : "#4b8a7b"
    readonly property color oldWeight: dark ? "#ac91e0" : "#795caa"
    readonly property color newWeight: dark ? "#dcc9ff" : "#ae92d3"
    readonly property color dailyAverage: dark ? "#81cfc2" : "#3e897c"
    readonly property real extraPlotHeight: width >= 992 ? Math.min(160, Math.max(0, (scroll.availableHeight - 475) / 2)) : 0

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

    function reload(reset) {
        if (!controller || !visible)
            return
        const previousCount = allPeriods.length
        const atEnd = pageStart === lastPage
        report = controller.periodStatistics(selectedYear)
        if (report.ok && selectedYear < report.firstYear) {
            selectedYear = report.firstYear
            report = controller.periodStatistics(selectedYear)
        }
        if (reset || (atEnd && previousCount !== allPeriods.length))
            showPage(lastPage)
        else {
            pageStart = Math.min(pageStart, lastPage)
            selectedPeriod = Math.max(0, Math.min(selectedPeriod, periods.length - 1))
        }
    }

    function showPage(start) {
        pageStart = Math.min(lastPage, Math.max(0, start))
        selectedPeriod = Math.max(0, periods.length - 1)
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
                    view.reload(true)
                }
                background: Rectangle {
                    radius: 10
                    color: view.tones.paper
                    border.color: yearInput.activeFocus ? view.tones.accent : view.tones.line
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: view.periods.length > 0
            Label {
                text: view.periods[view.selectedPeriod]?.range || ""
                color: view.tones.muted
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
            Button {
                visible: view.lastPage > 0
                enabled: view.pageStart > 0
                text: "‹"
                Accessible.name: qsTr("По-ранни ревизии")
                onClicked: view.showPage(view.pageStart - 12)
            }
            Button {
                visible: view.lastPage > 0
                enabled: view.pageStart < view.lastPage
                text: "›"
                Accessible.name: qsTr("По-късни ревизии")
                onClicked: view.showPage(view.pageStart + 12)
            }
        }
        Label {
            Layout.fillWidth: true
            visible: Boolean(view.report.forecast?.date)
            wrapMode: Text.WordWrap
            color: view.tones.accent
            text: view.report.forecast?.date
                ? qsTr("Прогноза до %1 · %2 €").arg(view.report.forecast.date).arg(
                      (view.report.forecast.profit / 100).toLocaleString(Qt.locale(view.localeName), "f", 2))
                : ""
            ToolTip.visible: forecastHover.hovered
            ToolTip.text: qsTr("Дневната средна печалба за текущия период, умножена по %1 дни до същия ден на следващия месец.")
                .arg(view.report.forecast?.days || 0)
            HoverHandler { id: forecastHover }
        }
        Label {
            Layout.fillWidth: true
            visible: view.report.ok === true && view.allPeriods.length === 0
            text: qsTr("Няма приключени ревизии през тази година.")
            color: view.tones.muted
        }
        Label {
            visible: Boolean(view.report.ok && view.report.partial)
            text: qsTr("Тире обозначава показател без запазена разбивка от стара ревизия.")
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
            visible: view.periods.length > 0
            contentWidth: availableWidth
            clip: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            ScrollBar.vertical: ScrollBar {
                objectName: "statisticsScrollBar"
                policy: scroll.contentHeight > scroll.availableHeight ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
            }

            ColumnLayout {
                width: scroll.availableWidth
                spacing: 10
                SalesChart {
                    Layout.fillWidth: true
                    objectName: "statisticsOverview"
                    overview: true
                    extraPlotHeight: view.extraPlotHeight
                    heading: qsTr("Обща печалба по ревизии")
                    unit: "€"
                    secondaryUnit: qsTr("€/ден")
                    localeName: view.localeName
                    periods: view.periods
                    selectedPeriod: view.selectedPeriod
                    tones: view.tones
                    series: [
                        {key: "total", color: view.tones.accent, label: qsTr("Общо")},
                        {key: "dailyAverage", secondary: true, color: view.dailyAverage, label: qsTr("Средно на ден")}
                    ]
                    onPeriodChosen: index => view.selectedPeriod = index
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: width >= 960 ? 3 : (width >= 630 ? 2 : 1)
                    uniformCellWidths: true
                    rowSpacing: 10
                    columnSpacing: 10

                    SalesChart {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        objectName: "statisticsGold"
                        heading: qsTr("Злато")
                        extraPlotHeight: view.extraPlotHeight
                        unit: "€"
                        secondaryUnit: view.grams
                        localeName: view.localeName
                        periods: view.periods
                        selectedPeriod: view.selectedPeriod
                        tones: view.tones
                        series: [
                            {key: "gold", color: view.oldGold, label: qsTr("Старо")},
                            {key: "newGold", color: view.newGold, label: qsTr("Ново")},
                            {key: "gold", measure: "weight", secondary: true, color: view.oldWeight, label: qsTr("Старо")},
                            {key: "newGold", measure: "weight", secondary: true, color: view.newWeight, label: qsTr("Ново")}
                        ]
                        onPeriodChosen: index => view.selectedPeriod = index
                    }
                    SalesChart {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        objectName: "statisticsSilver"
                        heading: qsTr("Сребро")
                        extraPlotHeight: view.extraPlotHeight
                        unit: "€"
                        secondaryUnit: view.grams
                        localeName: view.localeName
                        periods: view.periods
                        selectedPeriod: view.selectedPeriod
                        tones: view.tones
                        series: [
                            {key: "silver", color: view.oldSilver, label: qsTr("Старо")},
                            {key: "newSilver", color: view.newSilver, label: qsTr("Ново")},
                            {key: "silver", measure: "weight", secondary: true, color: view.oldWeight, label: qsTr("Старо")},
                            {key: "newSilver", measure: "weight", secondary: true, color: view.newWeight, label: qsTr("Ново")}
                        ]
                        onPeriodChosen: index => view.selectedPeriod = index
                    }
                    SalesChart {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        objectName: "statisticsElectronics"
                        heading: qsTr("Техника и GSM-и")
                        extraPlotHeight: view.extraPlotHeight
                        unit: "€"
                        localeName: view.localeName
                        periods: view.periods
                        selectedPeriod: view.selectedPeriod
                        tones: view.tones
                        series: [{key: "other", color: view.electronics, label: qsTr("Общо")}]
                        onPeriodChosen: index => view.selectedPeriod = index
                    }
                }
            }
        }
    }
}

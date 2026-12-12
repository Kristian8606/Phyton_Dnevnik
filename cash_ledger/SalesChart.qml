import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: chart
    required property string heading
    required property string unit
    required property string localeName
    required property var periods
    required property var series
    required property var tones
    required property int selectedPeriod
    property string secondaryUnit: ""
    property bool overview: false
    property real extraPlotHeight: 0
    signal periodChosen(int index)

    radius: 16
    color: tones.paper
    border.color: tones.line
    implicitHeight: content.implicitHeight + 24

    readonly property bool hasSecondaryScale: series.some(item => item.measure === "weight")
    readonly property int labelSpace: overview ? 44 : 32
    readonly property var averageSeries: series.find(item => item.key === "dailyAverage")
    readonly property var barSeries: series.filter(item => item.key !== "dailyAverage")
    readonly property int averageHeight: averageSeries ? 68 : 0
    readonly property var limits: {
        let primary = 0
        let secondary = 0
        let weightToProfitRatio = 0
        for (const period of periods) {
            let periodProfit = 0
            let periodWeight = 0
            for (const item of barSeries) {
                if (item.measure === "weight")
                    periodWeight = Math.max(periodWeight, value(period, item))
                else
                    periodProfit = Math.max(periodProfit, value(period, item))
            }
            primary = Math.max(primary, periodProfit)
            secondary = Math.max(secondary, periodWeight)
            if (periodProfit > 0)
                weightToProfitRatio = Math.max(weightToProfitRatio, periodWeight / periodProfit)
        }
        const primaryLimit = scaleLimit(primary)
        // Use one gram scale, keeping each weight bar within 80% of the taller amount bar.
        if (primary > 0)
            secondary = Math.max(weightToProfitRatio, secondary / primary) * primaryLimit / 0.8
        return {primary: primaryLimit, secondary: scaleLimit(secondary)}
    }

    function scaleLimit(maximum) {
        const step = Math.max(100, 10 ** Math.floor(Math.log10(Math.max(100, maximum / 2))))
        return Math.max(2 * step, Math.ceil(maximum / step) * step)
    }

    function value(period, item) {
        if (!period)
            return 0
        return item.measure === "weight" ? period.weight[item.key] : period.profit[item.key]
    }

    function formatted(value, secondary) {
        if (value === null)
            return "—"
        return (value / 100).toLocaleString(Qt.locale(localeName), "f", 2) + " " +
               (secondary ? secondaryUnit : unit)
    }

    function tick(value) {
        return (value / 100).toLocaleString(Qt.locale(localeName), "f", 0)
    }

    function periodValue(period) {
        if (!period)
            return "—"
        const amounts = series.filter(item => !item.secondary).map(item => value(period, item))
        return amounts.includes(null) ? "—" : formatted(amounts.reduce((sum, amount) => sum + amount, 0))
    }

    function details(period) {
        return series.map(item => item.label + " " + formatted(value(period, item), item.secondary)).join(" · ")
    }

    function shortValue(value, width) {
        if (value === null)
            return "—"
        const locale = Qt.locale(localeName)
        const amount = value / 100
        const exact = amount.toLocaleString(locale, "f", value % 100 ? 2 : 0)
        if (axisFont.advanceWidth(exact) <= width)
            return exact
        if (amount >= 1000000)
            return (amount / 1000000).toLocaleString(locale, "f", 1) + "M"
        if (amount >= 1000)
            return (amount / 1000).toLocaleString(locale, "f", 1) + "k"
        return amount.toLocaleString(locale, "f", 0)
    }

    FontMetrics {
        id: axisFont
        font.pixelSize: 10
    }

    component AxisLabel: Label {
        font: axisFont.font
        color: chart.tones.muted
        horizontalAlignment: Text.AlignHCenter
    }

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: 12
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            Label {
                text: chart.heading
                color: chart.tones.ink
                font.pixelSize: chart.overview ? 17 : 15
                font.weight: Font.DemiBold
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
            Label {
                text: chart.periodValue(chart.periods[chart.selectedPeriod])
                color: chart.tones.accent
                font.pixelSize: chart.overview ? 19 : 15
                font.weight: Font.DemiBold
            }
        }

        Item {
            id: plot
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: (chart.overview ? 84 : 75) + chart.labelSpace + chart.averageHeight + chart.extraPlotHeight
            readonly property int barBottomMargin: chart.labelSpace + chart.averageHeight
            readonly property real leftGutter: Math.ceil(Math.max(
                axisFont.advanceWidth(chart.tick(chart.limits.primary) + " " + chart.unit),
                chart.averageSeries ? axisFont.advanceWidth(chart.secondaryUnit) : 0
            )) + 7
            readonly property real rightGutter: chart.hasSecondaryScale
                ? Math.ceil(axisFont.advanceWidth(chart.tick(chart.limits.secondary) + " " + chart.secondaryUnit)) + 7 : 0

            Item {
                anchors.fill: graph
                anchors.topMargin: 4
                anchors.bottomMargin: plot.barBottomMargin
                Repeater {
                    model: 3
                    Rectangle {
                        required property int index
                        width: parent.width
                        y: parent.height * index / 2
                        height: 1
                        color: chart.tones.thinLine
                    }
                }
            }

            Repeater {
                model: 3
                Item {
                    required property int index
                    width: plot.width
                    height: axisFont.height
                    y: 4 + (plot.height - plot.barBottomMargin - 4) * index / 2 - height / 2
                    AxisLabel {
                        width: plot.leftGutter - 4
                        text: index === 0 ? chart.tick(chart.limits.primary) + " " + chart.unit
                                          : chart.tick(chart.limits.primary * (2 - index) / 2)
                        horizontalAlignment: Text.AlignRight
                    }
                    AxisLabel {
                        visible: chart.hasSecondaryScale
                        anchors.right: parent.right
                        width: Math.max(0, plot.rightGutter - 4)
                        text: index === 0 ? chart.tick(chart.limits.secondary) + " " + chart.secondaryUnit
                                          : chart.tick(chart.limits.secondary * (2 - index) / 2)
                        horizontalAlignment: Text.AlignLeft
                    }
                }
            }

            Row {
                id: graph
                anchors.fill: parent
                anchors.leftMargin: plot.leftGutter
                anchors.rightMargin: plot.rightGutter
                Repeater {
                    model: chart.periods
                    delegate: Button {
                        id: periodButton
                        required property int index
                        required property var modelData
                        width: graph.width / Math.max(1, chart.periods.length)
                        height: graph.height
                        padding: 0
                        hoverEnabled: true
                        readonly property bool selected: chart.selectedPeriod === index
                        readonly property string info: modelData.range + " · " + chart.details(modelData)
                        Accessible.name: info
                        ToolTip.visible: hovered && enabled
                        ToolTip.text: info
                        ToolTip.delay: 280
                        onClicked: chart.periodChosen(index)
                        background: Rectangle {
                            radius: 7
                            color: (periodButton.selected || periodButton.hovered) ? chart.tones.selected : "transparent"
                            border.color: periodButton.visualFocus ? chart.tones.accent : "transparent"
                        }
                        contentItem: Item {
                            Row {
                                id: bars
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: plot.barBottomMargin
                                spacing: 2
                                readonly property real widthFraction: chart.hasSecondaryScale ? 0.88 : 0.62
                                readonly property real columnWidth: Math.min(37, Math.max(2,
                                    (periodButton.width * widthFraction - (chart.barSeries.length - 1) * spacing) / chart.barSeries.length))
                                Repeater {
                                    model: chart.barSeries
                                    Item {
                                        id: slot
                                        required property var modelData
                                        readonly property bool weight: modelData.measure === "weight"
                                        width: bars.columnWidth
                                        height: Math.max(0, periodButton.height - plot.barBottomMargin - 4)

                                        Rectangle {
                                            id: bar
                                            objectName: "statisticsBar_" + periodButton.index + "_"
                                                + (slot.weight ? "weight_" : "") + slot.modelData.key
                                            readonly property real amount: chart.value(periodButton.modelData, slot.modelData) || 0
                                            readonly property real maximum: slot.weight ? chart.limits.secondary : chart.limits.primary
                                            anchors.bottom: parent.bottom
                                            width: parent.width
                                            height: parent.height * amount / maximum
                                            visible: amount > 0
                                            radius: Math.min(width / 2, 4)
                                            color: slot.modelData.color

                                            Rectangle {
                                                objectName: "statisticsSmallBarMarker"
                                                anchors.bottom: bar.bottom
                                                width: bar.width
                                                height: 2
                                                radius: 1
                                                visible: bar.amount > 0 && bar.height < height
                                                color: bar.color
                                            }
                                        }
                                    }
                                }
                            }
                            Column {
                                width: parent.width
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 1
                                spacing: 0
                                AxisLabel {
                                    width: parent.width
                                    height: 13
                                    text: periodButton.modelData.active
                                        ? (width < 35 ? qsTr("Тек.") : qsTr("Текущ"))
                                        : (width < 35 ? periodButton.modelData.shortName.slice(0, 3) : periodButton.modelData.shortName)
                                    elide: Text.ElideRight
                                }
                                AxisLabel {
                                    width: parent.width
                                    height: 14
                                    text: periodButton.modelData.date
                                    color: periodButton.selected ? chart.tones.accent : chart.tones.ink
                                    font.weight: periodButton.selected ? Font.DemiBold : Font.Normal
                                    font.pixelSize: width < 35 ? 9 : 10
                                }
                                AxisLabel {
                                    objectName: chart.overview ? "statisticsPeriodProfit_" + periodButton.index : ""
                                    visible: chart.overview
                                    width: parent.width
                                    height: 12
                                    text: chart.shortValue(periodButton.modelData.profit.total, width - axisFont.advanceWidth(" " + chart.unit) - 2)
                                          + " " + chart.unit
                                    color: chart.tones.ink
                                    fontSizeMode: Text.HorizontalFit
                                    minimumPixelSize: 8
                                }
                            }
                        }
                    }
                }
            }

            Item {
                id: averageTrack
                objectName: chart.averageSeries ? "statisticsDailyAverageTrack" : ""
                visible: Boolean(chart.averageSeries)
                anchors.left: graph.left
                anchors.right: graph.right
                anchors.bottom: graph.bottom
                anchors.bottomMargin: chart.labelSpace
                height: chart.averageHeight

                readonly property real maximum: chart.scaleLimit(chart.periods.reduce(
                    (maximum, period) => Math.max(maximum, period.profit.dailyAverage ?? 0), 0
                ))
                readonly property color ink: chart.averageSeries?.color || "transparent"
                readonly property real intervalWidth: width / Math.max(1, chart.periods.length)

                function position(amount) {
                    return height - 7 - Math.max(0, height - 32) * (amount ?? 0) / maximum
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.topMargin: 2
                    color: Qt.rgba(averageTrack.ink.r, averageTrack.ink.g, averageTrack.ink.b, 0.06)
                }
                Rectangle {
                    x: 0
                    y: averageTrack.position(0)
                    width: parent.width
                    height: 1
                    color: chart.tones.thinLine
                }

                Repeater {
                    model: chart.averageSeries ? chart.periods : []
                    Item {
                        id: averagePoint
                        required property int index
                        required property var modelData
                        x: (index + 0.5) * averageTrack.intervalWidth
                        y: averageTrack.position(amount)
                        readonly property var amount: modelData.profit.dailyAverage
                        readonly property var previousAmount: index > 0 ? chart.periods[index - 1]?.profit.dailyAverage : null
                        readonly property real rise: y - averageTrack.position(previousAmount)

                        Item {
                            visible: averagePoint.amount !== null && averagePoint.previousAmount != null
                            x: -averageTrack.intervalWidth
                            y: -averagePoint.rise
                            transformOrigin: Item.TopLeft
                            rotation: Math.atan2(averagePoint.rise, averageTrack.intervalWidth) * 180 / Math.PI
                            Rectangle {
                                y: -0.75
                                width: Math.hypot(averageTrack.intervalWidth, averagePoint.rise)
                                height: 1.5
                                color: averageTrack.ink
                            }
                        }
                        Rectangle {
                            objectName: "statisticsAveragePoint_" + averagePoint.index
                            visible: averagePoint.amount !== null
                            x: -width / 2
                            y: -height / 2
                            width: averagePoint.index === chart.selectedPeriod ? 8 : 6
                            height: width
                            radius: width / 2
                            color: averageTrack.ink
                        }
                        AxisLabel {
                            objectName: "statisticsAverageValue_" + averagePoint.index
                            visible: averagePoint.amount !== null
                            width: Math.max(0, averageTrack.intervalWidth - 3)
                            height: 15
                            x: -width / 2
                            y: -height - 5
                            text: chart.formatted(averagePoint.amount, false)
                            color: averageTrack.ink
                            font.weight: averagePoint.index === chart.selectedPeriod ? Font.DemiBold : Font.Normal
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: 8
                        }
                    }
                }
            }
            AxisLabel {
                objectName: chart.averageSeries ? "statisticsDailyAverageUnit" : ""
                visible: averageTrack.visible
                width: plot.leftGutter - 4
                y: averageTrack.y + 3
                text: chart.secondaryUnit
                color: averageTrack.ink
                horizontalAlignment: Text.AlignRight
            }
        }

        GridLayout {
            Layout.fillWidth: true
            Layout.minimumHeight: 18
            columns: chart.hasSecondaryScale && width < 525 ? 2 : Math.max(2, chart.series.length)
            columnSpacing: 10
            rowSpacing: 4
            Repeater {
                model: chart.series
                RowLayout {
                    required property var modelData
                    spacing: 4
                    Rectangle {
                        width: 7
                        height: 7
                        radius: 2
                        color: modelData.color
                    }
                    Label {
                        text: modelData.label
                        color: chart.tones.muted
                        font.pixelSize: 11
                    }
                    Label {
                        visible: chart.series.length > 1
                        text: {
                            let period = chart.periods[chart.selectedPeriod]
                            return period ? chart.formatted(chart.value(period, modelData), modelData.secondary) : "—"
                        }
                        color: chart.tones.ink
                        font.pixelSize: 11
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: 9
                        Layout.fillWidth: true
                    }
                }
            }
            Item { Layout.fillWidth: chart.series.length === 1 }
        }
    }
}

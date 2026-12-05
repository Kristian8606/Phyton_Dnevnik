import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: chart
    required property string heading
    required property string unit
    required property string localeName
    required property var months
    required property var series
    required property var tones
    required property int selectedMonth
    property string secondaryUnit: ""
    property bool overview: false
    property real extraPlotHeight: 0
    signal monthChosen(int index)

    radius: 16
    color: tones.paper
    border.color: tones.line
    implicitHeight: content.implicitHeight + 24

    readonly property bool hasSecondary: series.some(item => item.secondary)
    readonly property var limits: {
        let primary = 0
        let secondary = 0
        for (const month of months) {
            if (month.future)
                continue
            for (const item of series) {
                if (item.secondary)
                    secondary = Math.max(secondary, value(month, item))
                else
                    primary = Math.max(primary, value(month, item))
            }
        }
        return {primary: scaleLimit(primary), secondary: scaleLimit(secondary)}
    }

    function scaleLimit(maximum) {
        const step = Math.max(100, 10 ** Math.floor(Math.log10(Math.max(100, maximum / 2))))
        return Math.max(2 * step, Math.ceil(maximum / step) * step)
    }

    function value(month, item) {
        if (!month)
            return 0
        return item.measure === "weight" ? month.weight[item.key] : month.profit[item.key]
    }

    function formatted(value, secondary) {
        return (value / 100).toLocaleString(Qt.locale(localeName), "f", 2) + " " +
               (secondary ? secondaryUnit : unit)
    }

    function tick(value) {
        return (value / 100).toLocaleString(Qt.locale(localeName), "f", 0)
    }

    function monthValue(month) {
        if (!month || month.future || incomplete(month))
            return "—"
        return formatted(series.filter(item => !item.secondary).reduce((sum, item) => sum + value(month, item), 0))
    }

    function incomplete(month) {
        return overview ? month.incompleteProfit : month.incompleteSales
    }

    function details(month) {
        if (incomplete(month))
            return qsTr("Непълни данни")
        if (series.length === 1)
            return monthValue(month)
        return series.map(item => item.label + " " + formatted(value(month, item), item.secondary)).join(" · ")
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
                text: chart.monthValue(chart.months[chart.selectedMonth])
                color: chart.tones.accent
                font.pixelSize: chart.overview ? 19 : 15
                font.weight: Font.DemiBold
            }
        }

        Item {
            id: plot
            Layout.fillWidth: true
            Layout.preferredHeight: (chart.overview ? 103 : 94) + chart.extraPlotHeight
            readonly property real leftGutter: Math.ceil(axisFont.advanceWidth(chart.tick(chart.limits.primary) + " " + chart.unit)) + 7
            readonly property real rightGutter: chart.hasSecondary
                ? Math.ceil(axisFont.advanceWidth(chart.tick(chart.limits.secondary) + " " + chart.secondaryUnit)) + 7 : 0

            Item {
                anchors.fill: graph
                anchors.topMargin: 4
                anchors.bottomMargin: 19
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
                    y: 4 + (plot.height - 23) * index / 2 - height / 2
                    AxisLabel {
                        width: plot.leftGutter - 4
                        text: index === 0 ? chart.tick(chart.limits.primary) + " " + chart.unit
                                          : chart.tick(chart.limits.primary * (2 - index) / 2)
                        horizontalAlignment: Text.AlignRight
                    }
                    AxisLabel {
                        visible: chart.hasSecondary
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
                    model: chart.months
                    delegate: Button {
                        id: monthButton
                        required property int index
                        required property var modelData
                        width: graph.width / 12
                        height: graph.height
                        padding: 0
                        hoverEnabled: true
                        enabled: !modelData.future
                        readonly property bool selected: chart.selectedMonth === index
                        readonly property string info: modelData.name + " · " + chart.details(modelData)
                        Accessible.name: info
                        ToolTip.visible: hovered && enabled
                        ToolTip.text: info
                        ToolTip.delay: 280
                        onClicked: chart.monthChosen(index)
                        background: Rectangle {
                            radius: 7
                            color: (monthButton.selected || monthButton.hovered) ? chart.tones.selected : "transparent"
                            border.color: monthButton.visualFocus ? chart.tones.accent : "transparent"
                        }
                        contentItem: Item {
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 19
                                spacing: 2
                                Repeater {
                                    model: chart.series
                                    Rectangle {
                                        required property var modelData
                                        readonly property real amount: chart.value(monthButton.modelData, modelData)
                                        readonly property real maximum: modelData.secondary ? chart.limits.secondary : chart.limits.primary
                                        width: Math.min(37, Math.max(2, (monthButton.width * 0.62 - (chart.series.length - 1) * 2) / chart.series.length))
                                        height: Math.max(0, (monthButton.height - 23) * amount / maximum)
                                        anchors.bottom: parent.bottom
                                        visible: amount > 0 && !monthButton.modelData.future
                                        radius: Math.min(width / 2, 4)
                                        color: modelData.color
                                        opacity: chart.incomplete(monthButton.modelData) ? 0.52 : 1
                                    }
                                }
                            }
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 2
                                text: (graph.width >= 290 ? monthButton.modelData.shortName : (monthButton.index + 1).toString())
                                      + (chart.incomplete(monthButton.modelData) ? "*" : "")
                                color: monthButton.selected ? chart.tones.accent : chart.tones.muted
                                font.pixelSize: 10
                                font.weight: monthButton.selected ? Font.DemiBold : Font.Normal
                                opacity: monthButton.enabled ? 1 : 0.55
                            }
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.minimumHeight: 18
            spacing: 10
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
                            let month = chart.months[chart.selectedMonth]
                            return (month && !chart.incomplete(month) && !month.future)
                                ? chart.formatted(chart.value(month, modelData), modelData.secondary) : "—"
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

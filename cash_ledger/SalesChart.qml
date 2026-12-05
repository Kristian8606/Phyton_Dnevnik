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
    property bool weight: false
    property bool overview: false
    property real extraPlotHeight: 0
    signal monthChosen(int index)

    radius: 16
    color: tones.paper
    border.color: tones.line
    implicitHeight: content.implicitHeight + 24

    readonly property real maximum: {
        let maximum = 0
        for (const month of months) {
            for (const item of series)
                maximum = Math.max(maximum, value(month, item.key))
        }
        return maximum ? maximum : 100
    }

    function value(month, key) {
        if (!month)
            return 0
        return weight ? month.weight[key] : month.profit[key]
    }

    function formatted(value) {
        return (value / 100).toLocaleString(Qt.locale(localeName), "f", 2) + " " + unit
    }

    function monthValue(month) {
        if (!month || month.future || month.incomplete)
            return "—"
        return formatted(series.reduce((sum, item) => sum + value(month, item.key), 0))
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
            Layout.fillWidth: true
            Layout.preferredHeight: (chart.overview ? 103 : 94) + chart.extraPlotHeight

            Column {
                anchors.fill: graph
                anchors.bottomMargin: 19
                Repeater {
                    model: 3
                    Item {
                        width: parent.width
                        height: parent.height / 3
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 1
                            color: chart.tones.thinLine
                        }
                    }
                }
            }

            Row {
                id: graph
                anchors.fill: parent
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
                        readonly property string info: modelData.name + " · " +
                            (modelData.incomplete ? qsTr("Непълни данни") : chart.monthValue(modelData))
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
                                        readonly property real amount: chart.value(monthButton.modelData, modelData.key)
                                        width: Math.min(37, Math.max(2, (monthButton.width * 0.62 - (chart.series.length - 1) * 2) / chart.series.length))
                                        height: Math.max(0, (monthButton.height - 23) * amount / chart.maximum)
                                        anchors.bottom: parent.bottom
                                        visible: amount > 0 && !monthButton.modelData.future
                                        radius: Math.min(width / 2, 4)
                                        color: modelData.color
                                        opacity: monthButton.modelData.incomplete ? 0.52 : 1
                                    }
                                }
                            }
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 2
                                text: (graph.width >= 340 ? monthButton.modelData.shortName : (monthButton.index + 1).toString())
                                      + (monthButton.modelData.incomplete ? "*" : "")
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
                            return (month && !month.incomplete && !month.future) ? chart.formatted(chart.value(month, modelData.key)) : "—"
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

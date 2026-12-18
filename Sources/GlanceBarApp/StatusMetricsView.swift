import AppKit
import GlanceBarCore

private let metricColumnWidth: CGFloat = 36
private let metricColumnSpacing: CGFloat = 0
private let networkColumnWidth: CGFloat = 58
private let labelY: CGFloat = 12
private let valueY: CGFloat = 2
private let labelFontSize: CGFloat = 8
private let valueFontSize: CGFloat = 11
private let networkFontSize: CGFloat = 9
private let networkValueWidth: CGFloat = 32
private let networkUnitXOffset: CGFloat = 36

private struct RenderedMetricColumn: Equatable {
    let rect: NSRect
    let content: Content

    enum Content: Equatable {
        case percentage(label: String, value: String, labelColor: NSColor, valueColor: NSColor)
        case network(upload: ThroughputFormat?, download: ThroughputFormat?, uploadColor: NSColor, downloadColor: NSColor)
    }
}

class StatusMetricsView: NSView {
    private var renderedColumns: [RenderedMetricColumn] = []
    private lazy var labelFont = getLabelFont()
    private lazy var valueFont = getValueFont()
    private lazy var networkFont = getNetworkFont()
    private lazy var networkParagraphStyle: NSParagraphStyle = {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .right

        return paragraphStyle
    }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        updateRenderedColumns()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    static func preferredSize(configuration: AppConfiguration) -> NSSize {
        let metrics = getEnabledMetrics(configuration: configuration)

        guard !metrics.isEmpty else {
            return NSSize(width: 24, height: 24)
        }

        return NSSize(width: metrics.reduce(CGFloat(0)) { width, metricConfiguration in
            width + getMetricWidth(metricID: metricConfiguration.id) + metricColumnSpacing
        }, height: 24)
    }

    var configuration = makeDefaultAppConfiguration() {
        didSet {
            updateRenderedColumns()
        }
    }

    var snapshot = MetricsSnapshot() {
        didSet {
            if snapshot != oldValue {
                updateRenderedColumns()
            }
        }
    }

    var adaptiveColorsByRoleID: [String: NSColor] = [:] {
        didSet {
            if adaptiveColorsByRoleID != oldValue {
                updateRenderedColumns()
            }
        }
    }

    override var intrinsicContentSize: NSSize {
        Self.preferredSize(configuration: configuration)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        for column in renderedColumns where needsToDraw(column.rect) {
            drawColumn(column)
        }
    }

    private func updateRenderedColumns() {
        let previousColumns = renderedColumns
        var metricX: CGFloat = 0
        var updatedColumns: [RenderedMetricColumn] = []

        for metricConfiguration in Self.getEnabledMetrics(configuration: configuration) {
            let metricID = metricConfiguration.id
            let columnRect = NSRect(x: metricX, y: 0, width: Self.getMetricWidth(metricID: metricID), height: 24)
            let column = getRenderedColumn(metric: metricConfiguration, rect: columnRect)
            updatedColumns.append(column)

            if !previousColumns.contains(column) {
                setNeedsDisplay(columnRect)
            }

            metricX += columnRect.width + metricColumnSpacing
        }

        for previousColumn in previousColumns {
            if !updatedColumns.contains(where: { $0.rect == previousColumn.rect }) {
                setNeedsDisplay(previousColumn.rect)
            }
        }

        renderedColumns = updatedColumns
    }

    private func getRenderedColumn(metric: MetricConfiguration, rect: NSRect) -> RenderedMetricColumn {
        let metricID = metric.id

        if metricID == networkMetricID {
            return RenderedMetricColumn(
                rect: rect,
                content: .network(
                    upload: snapshot.networkUploadBytesPerSecond.map { ByteFormatter.formatThroughputParts(bytesPerSecond: $0) },
                    download: snapshot.networkDownloadBytesPerSecond.map { ByteFormatter.formatThroughputParts(bytesPerSecond: $0) },
                    uploadColor: getDrawableColor(adaptiveColorsByRoleID[uploadColorKey] ?? configuration.uploadColor),
                    downloadColor: getDrawableColor(adaptiveColorsByRoleID[downloadColorKey] ?? configuration.downloadColor)
                )
            )
        }

        let maybePercent: Int?

        if metricID == cpuMetricID {
            maybePercent = snapshot.cpuUsagePercent
        } else if metricID == gpuMetricID {
            maybePercent = snapshot.gpuUsagePercent
        } else if metricID == ramMetricID {
            maybePercent = snapshot.ramUsagePercent
        } else {
            maybePercent = snapshot.ssdUsagePercent
        }

        return RenderedMetricColumn(
            rect: rect,
            content: .percentage(
                label: metric.shortLabel,
                value: formatPercentage(maybePercent),
                labelColor: getDrawableColor(adaptiveColorsByRoleID[labelTextColorKey] ?? configuration.labelTextColor),
                valueColor: getDrawableColor(maybePercent.map(getValueColor) ?? adaptiveColorsByRoleID[baseTextColorKey] ?? configuration.baseTextColor)
            )
        )
    }

    private static func getEnabledMetrics(configuration: AppConfiguration) -> [MetricConfiguration] {
        configuration.orderedMetricIDs.compactMap { metricID in
            guard configuration.enabledMetricIDs.contains(metricID) else {
                return nil
            }

            return getMetricConfiguration(id: metricID)
        }
    }

    private static func getMetricWidth(metricID: String) -> CGFloat {
        if metricID == networkMetricID {
            return networkColumnWidth
        }

        return metricColumnWidth
    }

    private func drawColumn(_ column: RenderedMetricColumn) {
        let x = column.rect.minX

        if case let .percentage(label, value, labelColor, valueColor) = column.content {
            label.draw(at: NSPoint(x: x, y: labelY), withAttributes: [.font: labelFont, .foregroundColor: labelColor])
            value.draw(at: NSPoint(x: x, y: valueY), withAttributes: [.font: valueFont, .foregroundColor: valueColor])
        } else if case let .network(upload, download, uploadColor, downloadColor) = column.content {
            drawNetworkRow(upload, x: x, y: labelY, color: uploadColor)
            drawNetworkRow(download, x: x, y: valueY, color: downloadColor)
        }
    }

    private func drawNetworkRow(_ throughput: ThroughputFormat?, x: CGFloat, y: CGFloat, color: NSColor) {
        (throughput?.value ?? "-").draw(
            in: NSRect(x: x, y: y, width: networkValueWidth, height: networkFontSize + 2),
            withAttributes: [.font: networkFont, .paragraphStyle: networkParagraphStyle, .foregroundColor: color]
        )
        throughput?.unit.draw(
            at: NSPoint(x: x + networkUnitXOffset, y: y),
            withAttributes: [.font: networkFont, .foregroundColor: color]
        )
    }

    private func getValueColor(percent: Int) -> NSColor {
        if percent > configuration.criticalThresholdPercent {
            return adaptiveColorsByRoleID[criticalColorKey] ?? configuration.criticalColor
        }

        if percent > configuration.warningThresholdPercent {
            return adaptiveColorsByRoleID[warningColorKey] ?? configuration.warningColor
        }

        return adaptiveColorsByRoleID[baseTextColorKey] ?? configuration.baseTextColor
    }

    private func getDrawableColor(_ color: NSColor) -> NSColor {
        color.usingColorSpace(.sRGB) ?? color.usingColorSpace(.deviceRGB) ?? .labelColor
    }

    private func getLabelFont() -> NSFont {
        NSFont(name: "Menlo", size: labelFontSize) ?? NSFont.systemFont(ofSize: labelFontSize, weight: .regular)
    }

    private func getValueFont() -> NSFont {
        NSFont(name: "Menlo", size: valueFontSize) ?? NSFont.monospacedDigitSystemFont(ofSize: valueFontSize, weight: .medium)
    }

    private func getNetworkFont() -> NSFont {
        NSFont(name: "Menlo", size: networkFontSize) ?? NSFont.monospacedDigitSystemFont(ofSize: networkFontSize, weight: .medium)
    }
}

func formatPercentage(_ percent: Int?) -> String {
    percent.map { "\($0)%" } ?? "-"
}

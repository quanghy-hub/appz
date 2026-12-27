#if DEBUG
    import AppKit
    import AppzClipboard

    enum UIDebugCompositeRenderer {
        private static let minimumOutputWidth: CGFloat = 1200
        private static let maximumOutputWidth: CGFloat = 1800
        private static let outerPadding: CGFloat = 36
        private static let dividerHeight: CGFloat = 2
        private static let tableTopPadding: CGFloat = 24
        private static let tableBottomPadding: CGFloat = 28
        private static let rowPadding: CGFloat = 10
        private static let headerHeight: CGFloat = 34
        private static let minRowHeight: CGFloat = 64

        @MainActor
        static func renderPNG(draft: UIDebugCaptureDraft) -> (image: NSImage, data: Data)? {
            let outputImage = renderImage(draft: draft)
            guard let data = outputImage.pngData else { return nil }
            return (outputImage, data)
        }

        @MainActor
        static func renderImage(draft: UIDebugCaptureDraft) -> NSImage {
            let imageSize = draft.image.pixelSize
            let outputWidth = min(max(imageSize.width, minimumOutputWidth), maximumOutputWidth)
            let contentWidth = outputWidth - outerPadding * 2
            let imageScale = contentWidth / max(imageSize.width, 1)
            let renderedImageHeight = max(1, imageSize.height * imageScale)
            let tableLayout = makeTableLayout(issues: draft.issues, contentWidth: contentWidth)
            let outputHeight = outerPadding + renderedImageHeight + dividerHeight + tableLayout.height + outerPadding
            let outputSize = NSSize(width: outputWidth, height: outputHeight)

            // Vẽ vào bitmap rep đúng kích thước pixel mong muốn thay vì lockFocus():
            // backing store của NSImage trên Retina là 2x nên PNG xuất ra bị gấp đôi và nét 1pt bị mờ.
            guard let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int(outputWidth),
                pixelsHigh: Int(outputHeight),
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
                return NSImage()
            }
            bitmap.size = outputSize
            let outputImage = NSImage(size: outputSize)
            outputImage.addRepresentation(bitmap)

            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            defer { NSGraphicsContext.restoreGraphicsState() }

            NSColor.white.setFill()
            NSRect(origin: .zero, size: outputSize).fill()

            let tableRect = NSRect(
                x: outerPadding,
                y: outerPadding,
                width: contentWidth,
                height: tableLayout.height
            )
            drawTable(issues: draft.issues, layout: tableLayout, in: tableRect)

            NSColor(calibratedWhite: 0.78, alpha: 1).setFill()
            NSRect(x: 0, y: tableRect.maxY, width: outputWidth, height: dividerHeight).fill()

            let imageRect = NSRect(
                x: outerPadding,
                y: tableRect.maxY + dividerHeight,
                width: contentWidth,
                height: renderedImageHeight
            )
            draft.image.draw(in: imageRect)
            drawIssueOverlays(draft.issues, in: imageRect)

            return outputImage
        }

        private static func makeTableLayout(issues: [UIDebugIssue], contentWidth: CGFloat) -> TableLayout {
            let columns = TableColumn.defaultColumns(contentWidth: contentWidth)
            let rows = issues.map { issue in
                let values = tableValues(for: issue)
                let measured = zip(columns, values).map { column, value in
                    measuredHeight(value, width: column.width - rowPadding * 2, font: .systemFont(ofSize: 17))
                }
                return max(minRowHeight, (measured.max() ?? 0) + rowPadding * 2)
            }
            let height = tableTopPadding + headerHeight + rows.reduce(0, +) + tableBottomPadding
            return TableLayout(columns: columns, rowHeights: rows, height: height)
        }

        private static func drawIssueOverlays(_ issues: [UIDebugIssue], in imageRect: NSRect) {
            for issue in issues {
                guard let normalizedRect = issue.normalizedRect else { continue }
                let rect = denormalized(normalizedRect, in: imageRect)
                NSColor.systemRed.setStroke()
                let path = NSBezierPath(rect: rect)
                path.lineWidth = 2
                path.stroke()
                drawBadge(number: issue.number, near: rect)
            }
        }

        private static func drawBadge(number: Int, near rect: NSRect) {
            let badgeSize = NSSize(width: 34, height: 30)
            let badgeRect = NSRect(
                x: max(rect.minX + 6, 0),
                y: max(rect.maxY - badgeSize.height - 6, 0),
                width: badgeSize.width,
                height: badgeSize.height
            )
            NSColor.systemRed.setFill()
            NSBezierPath(roundedRect: badgeRect, xRadius: 5, yRadius: 5).fill()

            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: 20),
                .foregroundColor: NSColor.white,
                .paragraphStyle: paragraph
            ]
            NSString(string: "\(number)").draw(in: badgeRect.insetBy(dx: 0, dy: 3), withAttributes: attributes)
        }

        private static func drawTable(issues: [UIDebugIssue], layout: TableLayout, in rect: NSRect) {
            let headerY = rect.maxY - tableTopPadding - headerHeight
            drawHeader(layout: layout, x: rect.minX, y: headerY)

            var rowTop = headerY
            for (issue, rowHeight) in zip(issues, layout.rowHeights) {
                let rowRect = NSRect(x: rect.minX, y: rowTop - rowHeight, width: rect.width, height: rowHeight)
                drawRow(issue: issue, layout: layout, in: rowRect)
                rowTop = rowRect.minY
            }
        }

        private static func drawHeader(layout: TableLayout, x: CGFloat, y: CGFloat) {
            NSColor(calibratedWhite: 0.94, alpha: 1).setFill()
            NSRect(x: x, y: y, width: layout.contentWidth, height: headerHeight).fill()
            drawHorizontalLine(y: y, width: layout.contentWidth)
            drawHorizontalLine(y: y + headerHeight, width: layout.contentWidth)

            var columnX = x
            for column in layout.columns {
                drawVerticalLine(x: columnX, y: y, height: headerHeight)
                drawText(column.title, in: NSRect(x: columnX + rowPadding, y: y + 8, width: column.width - rowPadding * 2, height: 22), bold: true)
                columnX += column.width
            }
            drawVerticalLine(x: x + layout.contentWidth, y: y, height: headerHeight)
        }

        private static func drawRow(issue: UIDebugIssue, layout: TableLayout, in rowRect: NSRect) {
            NSColor.white.setFill()
            rowRect.fill()
            drawHorizontalLine(y: rowRect.minY, width: layout.contentWidth)

            var columnX = rowRect.minX
            let values = tableValues(for: issue)
            for (column, value) in zip(layout.columns, values) {
                drawVerticalLine(x: columnX, y: rowRect.minY, height: rowRect.height)
                let textRect = NSRect(
                    x: columnX + rowPadding,
                    y: rowRect.minY + rowPadding,
                    width: column.width - rowPadding * 2,
                    height: rowRect.height - rowPadding * 2
                )
                drawText(value, in: textRect, bold: column.title == "#")
                columnX += column.width
            }
            drawVerticalLine(x: rowRect.maxX, y: rowRect.minY, height: rowRect.height)
        }

        private static func tableValues(for issue: UIDebugIssue) -> [String] {
            [
                "\(issue.number)",
                normalizedText(issue.note)
            ]
        }

        private static func normalizedText(_ text: String) -> String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "-" : trimmed
        }

        private static func measuredHeight(_ text: String, width: CGFloat, font: NSFont) -> CGFloat {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byWordWrapping
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .paragraphStyle: paragraph
            ]
            return NSString(string: normalizedText(text)).boundingRect(
                with: NSSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attributes
            ).height
        }

        private static func drawText(_ text: String, in rect: NSRect, bold: Bool) {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byWordWrapping
            let attributes: [NSAttributedString.Key: Any] = [
                .font: bold ? NSFont.boldSystemFont(ofSize: 16) : NSFont.systemFont(ofSize: 16),
                .foregroundColor: NSColor.black,
                .paragraphStyle: paragraph
            ]
            NSString(string: text).draw(in: rect, withAttributes: attributes)
        }

        private static func drawHorizontalLine(y: CGFloat, width: CGFloat) {
            NSColor(calibratedWhite: 0.82, alpha: 1).setFill()
            NSRect(x: outerPadding, y: y, width: width, height: 1).fill()
        }

        private static func drawVerticalLine(x: CGFloat, y: CGFloat, height: CGFloat) {
            NSColor(calibratedWhite: 0.86, alpha: 1).setFill()
            NSRect(x: x, y: y, width: 1, height: height).fill()
        }

        private static func denormalized(_ normalizedRect: CGRect, in imageRect: NSRect) -> NSRect {
            NSRect(
                x: imageRect.minX + normalizedRect.minX * imageRect.width,
                y: imageRect.minY + (1 - normalizedRect.maxY) * imageRect.height,
                width: normalizedRect.width * imageRect.width,
                height: normalizedRect.height * imageRect.height
            )
        }
    }

    private struct TableLayout {
        var columns: [TableColumn]
        var rowHeights: [CGFloat]
        var height: CGFloat

        var contentWidth: CGFloat {
            columns.reduce(0) { $0 + $1.width }
        }
    }

    private struct TableColumn {
        var title: String
        var width: CGFloat

        static func defaultColumns(contentWidth: CGFloat) -> [TableColumn] {
            [
                TableColumn(title: "#", width: 52),
                TableColumn(title: "Note", width: contentWidth - 52)
            ]
        }
    }

    private extension NSImage {
        var pixelSize: NSSize {
            if let representation = representations.first {
                return NSSize(width: representation.pixelsWide, height: representation.pixelsHigh)
            }
            return size
        }
    }
#endif

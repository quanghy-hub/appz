#if DEBUG
    import CoreGraphics
    import Foundation

    enum UIDebugGeometry {
        static func fittedImageRect(imageSize: CGSize, bounds: CGRect) -> CGRect {
            guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else {
                return .zero
            }

            let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
            let width = imageSize.width * scale
            let height = imageSize.height * scale
            return CGRect(
                x: (bounds.width - width) / 2,
                y: (bounds.height - height) / 2,
                width: width,
                height: height
            )
        }

        static func normalizedRect(from start: CGPoint, to end: CGPoint, in imageRect: CGRect) -> CGRect {
            guard imageRect.width > 0, imageRect.height > 0 else { return .zero }
            let minX = min(start.x, end.x)
            let minY = min(start.y, end.y)
            let maxX = max(start.x, end.x)
            let maxY = max(start.y, end.y)
            return CGRect(
                x: (minX - imageRect.minX) / imageRect.width,
                y: (minY - imageRect.minY) / imageRect.height,
                width: max((maxX - minX) / imageRect.width, 0.001),
                height: max((maxY - minY) / imageRect.height, 0.001)
            )
        }

        static func denormalized(_ rect: CGRect, in imageRect: CGRect) -> CGRect {
            CGRect(
                x: imageRect.minX + rect.minX * imageRect.width,
                y: imageRect.minY + rect.minY * imageRect.height,
                width: rect.width * imageRect.width,
                height: rect.height * imageRect.height
            )
        }

        static func clamped(_ point: CGPoint, to rect: CGRect) -> CGPoint {
            CGPoint(
                x: min(max(point.x, rect.minX), rect.maxX),
                y: min(max(point.y, rect.minY), rect.maxY)
            )
        }
    }
#endif

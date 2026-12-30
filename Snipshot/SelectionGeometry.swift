import Cocoa

struct SelectionCropPlan: Equatable {
    /// Integral pixel rect inside the source `CGImage` (top-left origin).
    let pixelRect: CGRect
    /// Exact view-coordinate rect covered by `pixelRect` (bottom-left origin).
    /// Using `pointRect.size` as the cropped `NSImage.size` preserves the exact
    /// source pixel aspect ratio without stretching.
    let pointRect: NSRect
    /// Offset from `pointRect.origin` to the selection's original origin so
    /// selection-local annotations land on the exact pixels the user drew over.
    let annotationOrigin: NSPoint
}

/// CGWindowListCreateImage rounds its input in points, even at best resolution.
/// Capture enclosing whole points and use the overlay's pixel mapping to remove
/// only the padding. A half-point edge on Retina is a real row or column.
struct ScrollCaptureRegion {
    let selection: NSRect

    func captureBounds(primaryHeight: CGFloat) -> CGRect {
        let bounds = selection.integral
        return CGRect(x: bounds.minX, y: primaryHeight - bounds.maxY,
                      width: bounds.width, height: bounds.height)
    }

    func crop(_ image: CGImage) -> CGImage? {
        let bounds = selection.integral
        if bounds == selection { return image }
        guard let plan = SelectionGeometry.cropPlan(
            selectionRect: selection, viewBounds: bounds,
            pixelWidth: image.width, pixelHeight: image.height
        ) else { return nil }
        return image.cropping(to: plan.pixelRect)
    }
}

enum SelectionGeometry {
    static func clampPoint(_ point: NSPoint, to bounds: NSRect) -> NSPoint {
        NSPoint(
            x: min(max(point.x, bounds.minX), bounds.maxX),
            y: min(max(point.y, bounds.minY), bounds.maxY)
        )
    }

    static func clampRect(_ rect: NSRect, to bounds: NSRect) -> NSRect {
        let clamped = rect.standardized.intersection(bounds)
        guard !clamped.isNull, clamped.width > 0, clamped.height > 0 else {
            return .zero
        }
        return clamped
    }

    static func clampMovedOrigin(_ origin: NSPoint, size: NSSize, in bounds: NSRect) -> NSPoint {
        let clampedWidth = min(max(0, size.width), bounds.width)
        let clampedHeight = min(max(0, size.height), bounds.height)
        let maxX = max(bounds.minX, bounds.maxX - clampedWidth)
        let maxY = max(bounds.minY, bounds.maxY - clampedHeight)
        return NSPoint(
            x: min(max(origin.x, bounds.minX), maxX),
            y: min(max(origin.y, bounds.minY), maxY)
        )
    }

    static func cropPlan(
        selectionRect: NSRect,
        viewBounds: NSRect,
        pixelWidth: Int,
        pixelHeight: Int
    ) -> SelectionCropPlan? {
        guard viewBounds.width > 0, viewBounds.height > 0, pixelWidth > 0, pixelHeight > 0 else {
            return nil
        }

        let standardizedSelection = selectionRect.standardized
        let clippedSelection = standardizedSelection.intersection(viewBounds)
        guard !clippedSelection.isNull, clippedSelection.width > 0, clippedSelection.height > 0 else {
            return nil
        }

        let scaleX = CGFloat(pixelWidth) / viewBounds.width
        let scaleY = CGFloat(pixelHeight) / viewBounds.height

        let rawPixelRect = CGRect(
            x: (clippedSelection.origin.x - viewBounds.origin.x) * scaleX,
            y: (viewBounds.maxY - clippedSelection.maxY) * scaleY,
            width: clippedSelection.width * scaleX,
            height: clippedSelection.height * scaleY
        )
        let imagePixelBounds = CGRect(x: 0, y: 0, width: CGFloat(pixelWidth), height: CGFloat(pixelHeight))
        let pixelRect = rawPixelRect.integral.intersection(imagePixelBounds)
        guard !pixelRect.isNull, pixelRect.width > 0, pixelRect.height > 0 else {
            return nil
        }

        let pointRect = NSRect(
            x: viewBounds.origin.x + pixelRect.minX / scaleX,
            y: viewBounds.maxY - pixelRect.maxY / scaleY,
            width: pixelRect.width / scaleX,
            height: pixelRect.height / scaleY
        )
        let annotationOrigin = NSPoint(
            x: standardizedSelection.origin.x - pointRect.origin.x,
            y: standardizedSelection.origin.y - pointRect.origin.y
        )

        return SelectionCropPlan(
            pixelRect: pixelRect,
            pointRect: pointRect,
            annotationOrigin: annotationOrigin
        )
    }
}

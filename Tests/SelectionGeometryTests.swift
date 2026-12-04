import Cocoa

private struct SelectionGeometryTestFailure: Error {
    let message: String
}

@main
private enum SelectionGeometryTests {
    private static var testCount = 0

    static func main() throws {
        try test("clampPoint constrains multi-monitor overshoot to overlay bounds", testClampPoint)
        try test("clampRect clips overshooting selections and rejects empty intersections", testClampRect)
        try test("clampMovedOrigin keeps dragged and nudged selections inside screen bounds", testClampMovedOrigin)
        try test("cropPlan preserves exact coordinates for in-bounds selections across DPIs", testCropPlanInBounds)
        try test("cropPlan prevents horizontal stretch on right-edge multi-monitor overshoot", testCropPlanRightOvershoot)
        try test("cropPlan shifts annotationOrigin on left and bottom overshoot", testCropPlanLeftBottomOvershoot)
        try test("cropPlan handles fractional coordinates and non-zero view origins", testCropPlanFractionalAndOffsetBounds)

        print("SelectionGeometryTests: \(testCount) tests passed")
    }

    private static func testClampPoint() throws {
        let bounds = NSRect(x: 0, y: 0, width: 1920, height: 1080)
        try expect(
            SelectionGeometry.clampPoint(NSPoint(x: 2450, y: 500), to: bounds) == NSPoint(x: 1920, y: 500),
            "right-edge overshoot was not clamped"
        )
        try expect(
            SelectionGeometry.clampPoint(NSPoint(x: -300, y: 1200), to: bounds) == NSPoint(x: 0, y: 1080),
            "left/top overshoot was not clamped"
        )
        try expect(
            SelectionGeometry.clampPoint(NSPoint(x: 640, y: -40), to: bounds) == NSPoint(x: 640, y: 0),
            "bottom overshoot was not clamped"
        )
    }

    private static func testClampRect() throws {
        let bounds = NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let rightOvershoot = NSRect(x: 120, y: 80, width: 2400, height: 900)
        try expect(
            SelectionGeometry.clampRect(rightOvershoot, to: bounds) == NSRect(x: 120, y: 80, width: 1800, height: 900),
            "right-overshoot rect was not clipped to bounds"
        )

        let leftBottomOvershoot = NSRect(x: -100, y: -50, width: 500, height: 400)
        try expect(
            SelectionGeometry.clampRect(leftBottomOvershoot, to: bounds) == NSRect(x: 0, y: 0, width: 400, height: 350),
            "left/bottom overshoot rect was not clipped to bounds"
        )

        let completelyOutside = NSRect(x: 2000, y: 100, width: 300, height: 200)
        try expect(
            SelectionGeometry.clampRect(completelyOutside, to: bounds) == .zero,
            "completely out-of-bounds rect should clamp to zero"
        )
    }

    private static func testClampMovedOrigin() throws {
        let bounds = NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let size = NSSize(width: 600, height: 400)

        try expect(
            SelectionGeometry.clampMovedOrigin(NSPoint(x: 1500, y: 800), size: size, in: bounds) == NSPoint(x: 1320, y: 680),
            "moved selection was allowed past top/right screen edge"
        )
        try expect(
            SelectionGeometry.clampMovedOrigin(NSPoint(x: -25, y: -10), size: size, in: bounds) == NSPoint(x: 0, y: 0),
            "moved selection was allowed past bottom/left screen edge"
        )
        try expect(
            SelectionGeometry.clampMovedOrigin(NSPoint(x: 100, y: 100), size: NSSize(width: 2400, height: 1400), in: bounds) == NSPoint(x: 0, y: 0),
            "oversized selection did not pin cleanly to bounds origin"
        )
    }

    private static func testCropPlanInBounds() throws {
        let bounds = NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let selection = NSRect(x: 100, y: 200, width: 800, height: 500)

        for (scale, pw, ph) in [(1.0, 1920, 1080), (1.5, 2880, 1620), (2.0, 3840, 2160)] as [(CGFloat, Int, Int)] {
            guard let plan = SelectionGeometry.cropPlan(
                selectionRect: selection,
                viewBounds: bounds,
                pixelWidth: pw,
                pixelHeight: ph
            ) else {
                throw SelectionGeometryTestFailure(message: "cropPlan returned nil for scale \(scale)")
            }
            let expectedPixelRect = CGRect(
                x: 100 * scale,
                y: (1080 - 700) * scale,
                width: 800 * scale,
                height: 500 * scale
            )
            try expect(approximatelyEqual(plan.pixelRect, expectedPixelRect), "unexpected pixelRect at scale \(scale): \(plan.pixelRect)")
            try expect(approximatelyEqual(plan.pointRect, selection), "unexpected pointRect at scale \(scale): \(plan.pointRect)")
            try expect(approximatelyEqual(plan.annotationOrigin, .zero), "unexpected annotationOrigin at scale \(scale): \(plan.annotationOrigin)")
        }
    }

    private static func testCropPlanRightOvershoot() throws {
        // Exact multi-monitor bug scenario: pointer dragged 580pt onto the right-hand display.
        let bounds = NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let selection = NSRect(x: 100, y: 100, width: 2400, height: 800)

        guard let plan = SelectionGeometry.cropPlan(
            selectionRect: selection,
            viewBounds: bounds,
            pixelWidth: 3840,
            pixelHeight: 2160
        ) else {
            throw SelectionGeometryTestFailure(message: "cropPlan returned nil for right overshoot")
        }

        try expect(
            approximatelyEqual(plan.pixelRect, CGRect(x: 200, y: 360, width: 3640, height: 1600)),
            "right-overshoot pixelRect was wrong: \(plan.pixelRect)"
        )
        // Must match the clipped 1820pt width, never the unclipped 2400pt width.
        try expect(
            approximatelyEqual(plan.pointRect, NSRect(x: 100, y: 100, width: 1820, height: 800)),
            "right-overshoot pointRect stretched instead of clipping: \(plan.pointRect)"
        )
        try expect(
            approximatelyEqual(plan.annotationOrigin, .zero),
            "right-overshoot annotationOrigin should remain zero: \(plan.annotationOrigin)"
        )
    }

    private static func testCropPlanLeftBottomOvershoot() throws {
        let bounds = NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let selection = NSRect(x: -120, y: -40, width: 600, height: 400)

        guard let plan = SelectionGeometry.cropPlan(
            selectionRect: selection,
            viewBounds: bounds,
            pixelWidth: 3840,
            pixelHeight: 2160
        ) else {
            throw SelectionGeometryTestFailure(message: "cropPlan returned nil for left/bottom overshoot")
        }

        try expect(
            approximatelyEqual(plan.pixelRect, CGRect(x: 0, y: (1080 - 360) * 2, width: 960, height: 720)),
            "left/bottom overshoot pixelRect was wrong: \(plan.pixelRect)"
        )
        try expect(
            approximatelyEqual(plan.pointRect, NSRect(x: 0, y: 0, width: 480, height: 360)),
            "left/bottom overshoot pointRect was wrong: \(plan.pointRect)"
        )
        try expect(
            approximatelyEqual(plan.annotationOrigin, NSPoint(x: -120, y: -40)),
            "left/bottom overshoot annotationOrigin did not compensate for clipped origin: \(plan.annotationOrigin)"
        )
    }

    private static func testCropPlanFractionalAndOffsetBounds() throws {
        let bounds = NSRect(x: 10, y: 20, width: 400, height: 200)
        let selection = NSRect(x: 30.25, y: 40.25, width: 100.5, height: 50.5)

        guard let plan = SelectionGeometry.cropPlan(
            selectionRect: selection,
            viewBounds: bounds,
            pixelWidth: 800,
            pixelHeight: 400
        ) else {
            throw SelectionGeometryTestFailure(message: "cropPlan returned nil for fractional bounds")
        }

        try expect(plan.pixelRect == plan.pixelRect.integral, "pixelRect must be integral")
        try expect(plan.pixelRect.minX >= 0 && plan.pixelRect.maxX <= 800, "pixelRect X escaped image bounds")
        try expect(plan.pixelRect.minY >= 0 && plan.pixelRect.maxY <= 400, "pixelRect Y escaped image bounds")
        try expect(
            abs((plan.pixelRect.width / plan.pointRect.width) - 2.0) < 0.0001 &&
            abs((plan.pixelRect.height / plan.pointRect.height) - 2.0) < 0.0001,
            "pointRect size drifted from exact 2x pixel density"
        )
        try expect(
            approximatelyEqual(
                NSPoint(x: plan.pointRect.origin.x + plan.annotationOrigin.x, y: plan.pointRect.origin.y + plan.annotationOrigin.y),
                selection.origin
            ),
            "annotationOrigin + pointRect.origin did not reconstruct selection.origin"
        )
    }

    private static func approximatelyEqual(_ lhs: NSRect, _ rhs: NSRect, tolerance: CGFloat = 0.001) -> Bool {
        abs(lhs.origin.x - rhs.origin.x) <= tolerance &&
        abs(lhs.origin.y - rhs.origin.y) <= tolerance &&
        abs(lhs.size.width - rhs.size.width) <= tolerance &&
        abs(lhs.size.height - rhs.size.height) <= tolerance
    }

    private static func approximatelyEqual(_ lhs: NSPoint, _ rhs: NSPoint, tolerance: CGFloat = 0.001) -> Bool {
        abs(lhs.x - rhs.x) <= tolerance &&
        abs(lhs.y - rhs.y) <= tolerance
    }

    private static func expect(_ condition: Bool, _ message: String) throws {
        if !condition {
            throw SelectionGeometryTestFailure(message: message)
        }
    }

    private static func test(_ name: String, _ body: () throws -> Void) throws {
        do {
            try body()
            testCount += 1
            print("PASS: \(name)")
        } catch {
            throw SelectionGeometryTestFailure(message: "FAIL: \(name): \(error)")
        }
    }
}

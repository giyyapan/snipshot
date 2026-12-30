import Cocoa

private struct AnalysisTestFailure: Error {
    let message: String
}

@main
private enum StitchingImageAnalysisTests {
    static func main() throws {
        let previous = try makeFrame(startRow: 0, width: 160, height: 200)
        let current = try makeFrame(startRow: 20, width: 160, height: 200)
        guard let quality = ImageOverlapAnalyzer.measure(
            previous: previous,
            current: current,
            candidateVerticalDelta: 20
        ) else {
            throw AnalysisTestFailure(message: "overlap analysis returned nil")
        }

        try expect(abs(quality.refinedVerticalDelta - 20) <= 1, "refined delta was \(quality.refinedVerticalDelta)")
        try expect(quality.overlapRatio > 0.85, "unexpected overlap: \(quality.overlapRatio)")
        try expect(quality.residual < 0.01, "synthetic exact overlap residual was \(quality.residual)")

        let flatPrevious = try makeFlatFrame(value: 90, width: 160, height: 200)
        let flatCurrent = try makeFlatFrame(value: 90, width: 160, height: 200)
        guard let ambiguous = ImageOverlapAnalyzer.measure(
            previous: flatPrevious,
            current: flatCurrent,
            candidateVerticalDelta: 18
        ) else {
            throw AnalysisTestFailure(message: "flat overlap analysis returned nil")
        }
        let validation = StitchMatchValidator().validate(StitchMatchMeasurement(
            horizontalOffset: 0,
            verticalDelta: ambiguous.refinedVerticalDelta,
            overlapRatio: ambiguous.overlapRatio,
            residual: ambiguous.residual,
            secondBestResidual: ambiguous.secondBestResidual,
            previousSize: (160, 200),
            currentSize: (160, 200)
        ))
        try expect(validation == .rejected(.ambiguousMatch), "flat repeated content was not rejected: \(validation)")

        try testScrollCapture(offsets: [0, 2, 4, 6, 8, 10], direction: .down)
        try testScrollCapture(offsets: [0, 40, 113, 185], direction: .down)
        try testScrollCapture(offsets: [185, 113, 40, 0], direction: .up)
        print("StitchingImageAnalysisTests: 5 tests passed")
    }

    /// The overlay crops from an entire display. Later frames come from a
    /// whole-point window-server request, which must yield the same exact rows.
    private static func testScrollCapture(offsets: [Int], direction: StitchScrollDirection) throws {
        let screen = CGRect(x: -1512, y: -453, width: 260, height: 210)
        let selection = CGRect(x: -1506.5, y: -442, width: 244.5, height: 180.5)
        let region = ScrollCaptureRegion(selection: selection)
        let bounds = region.captureBounds(primaryHeight: 1440)
        try expect(bounds == bounds.integral, "CG capture must use whole points: \(bounds)")
        let sample = CGRect(x: (bounds.minX - screen.minX) * 2,
                            y: (bounds.minY - (1440 - screen.maxY)) * 2,
                            width: bounds.width * 2, height: bounds.height * 2)
        guard let plan = SelectionGeometry.cropPlan(
            selectionRect: selection, viewBounds: screen, pixelWidth: 520, pixelHeight: 420
        ) else { throw AnalysisTestFailure(message: "missing first-frame plan") }
        let document = try makeFrame(startRow: 0, width: 520, height: 640)
        let manager = StitchingManager()
        var rejections = [StitchMatchRejection]()
        manager.onFrameRejected = { rejections.append($0) }
        for (index, offset) in offsets.enumerated() {
            let rect = (index == 0 ? plan.pixelRect : sample).offsetBy(dx: 0, dy: CGFloat(offset))
            guard let captured = document.cropping(to: rect),
                  let frame = index == 0 ? captured : region.crop(captured) else {
                throw AnalysisTestFailure(message: "failed to crop sample \(index)")
            }
            try expect(frame.width == 489 && frame.height == 361, "frame \(index) lost a Retina edge")
            try expect(manager.addFrame(NSImage(cgImage: frame, size: selection.size)), "frame dropped")
        }

        var result: CGImage?
        var finished = false
        manager.finish { image in
            result = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            finished = true
        }
        let deadline = Date().addingTimeInterval(10)
        while !finished && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        try expect(rejections.isEmpty, "unexpected rejection: \(rejections)")
        var expectedRect = plan.pixelRect
        expectedRect.size.height += CGFloat(offsets.max()! - offsets.min()!)
        guard let result, let expected = document.cropping(to: expectedRect) else {
            throw AnalysisTestFailure(message: "stitching did not finish")
        }
        try expect(manager.lockedDirection == direction, "wrong direction for \(offsets)")
        try expect(result.width == expected.width && result.height == expected.height,
                   "offsets \(offsets) produced \(result.width)x\(result.height), expected \(expectedRect.size)")
        try expect(manager.stitchedPixelHeight == expectedRect.height, "preview did not match export")
        let pixels = try grayPixels(result)
        let reference = try grayPixels(expected)
        try expect(pixels == reference, "missing, duplicated or shifted pixels for \(offsets)")
    }

    private static func grayPixels(_ image: CGImage) throws -> Data {
        guard let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: image.width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = context.data else { throw AnalysisTestFailure(message: "missing gray buffer") }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Data(bytes: data, count: image.width * image.height)
    }

    private static func makeFrame(startRow: Int, width: Int, height: Int) throws -> CGImage {
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            let globalY = startRow + y
            for x in 0..<width {
                var value = UInt64(globalY * width + x) &+ 0x9e3779b97f4a7c15
                value = (value ^ (value >> 30)) &* 0xbf58476d1ce4e5b9
                value = (value ^ (value >> 27)) &* 0x94d049bb133111eb
                value ^= value >> 31
                pixels[y * width + x] = UInt8(truncatingIfNeeded: value)
            }
        }
        return try makeImage(pixels: pixels, width: width, height: height)
    }

    private static func makeFlatFrame(value: UInt8, width: Int, height: Int) throws -> CGImage {
        try makeImage(pixels: [UInt8](repeating: value, count: width * height), width: width, height: height)
    }

    private static func makeImage(pixels: [UInt8], width: Int, height: Int) throws -> CGImage {
        let data = Data(pixels) as CFData
        guard let provider = CGDataProvider(data: data),
              let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            throw AnalysisTestFailure(message: "failed to create test CGImage")
        }
        return image
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        if !condition() { throw AnalysisTestFailure(message: message) }
    }
}

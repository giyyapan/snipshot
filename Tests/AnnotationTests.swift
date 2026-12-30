import Cocoa

private struct AnnotationTestFailure: Error {
    let message: String
}

@main
private enum AnnotationTests {
    private static var testCount = 0

    static func main() throws {
        try test("toolbar groups stay compact and cycle deterministically", testToolGroupsAndCycling)
        try test("grouped tool preferences persist across annotation states", testGroupedToolPersistence)
        try test("toolbar menus avoid their dedicated triggers", testToolbarMenuPlacement)
        try test("secondary tool panels stay outside the selected image", testSecondaryPanelPlacement)
        try test("toolbar menu shortcuts keep contrast on the light surface", testToolbarMenuShortcutContrast)
        try test("toolbar menu rows hit test in their parent coordinates", testToolbarMenuItemHitTesting)
        try test("line geometry uses segment hit testing and endpoint handles", testLineGeometry)
        try test("circle geometry only hits the ellipse border", testCircleGeometry)
        try test("shape fill preference is shared, persistent, and legacy-safe", testShapeFillPreferenceAndCompatibility)
        try test("Mosaic and Blur modes persist and snapshot per element", testMosaicEffectState)
        try test("filled shapes hit their interiors without changing outline hit testing", testShapeFillHitTesting)
        try test("circle and highlight resize from four corners", testBoxResizeHandles)
        try test("resizable selection frames align with their handles", testResizableSelectionBounds)
        try test("new elements participate in move, duplicate, undo, and redo", testStateOperations)
        try test("shape fill survives copy, duplicate, undo, and redo", testShapeFillStateOperations)
        try test("line and circle render as unfilled strokes", testLineAndCircleRendering)
        try test("filled rectangles and circles render the selected color", testFilledShapeRendering)
        try test("highlight renders a stronger outside dim and lighter focus", testHighlightRendering)
        try test("glow style is shared, scoped, and scales with stroke width", testGlowStyleAndBounds)
        try test("vector and marker tools render a clear edge glow", testVectorGlowRendering)
        try test("glow preserves the sharp vector body color and alpha", testGlowPreservesBodyColorAndAlpha)
        try test("overlay and export share rendering without exporting selection UI", testOverlayAndExportRendering)
        try test("Mosaic preview and export sample the same frozen selection pixels", testMosaicFrozenSourceAlignment)
        try test("Gaussian Blur renders a smooth protected region", testGaussianBlurRendering)
        try test("Privacy Mosaic and Blur leak zero interior pixels across strengths and fractional bounds", testPrivacyMosaicZeroInteriorLeakage)
        try test("Privacy Mosaic and Blur cover the box even without a source", testPrivacyMosaicMissingSource)
        try test("overlapping Privacy Mosaic and Blur boxes never leak each other's interior pixels", testPrivacyMosaicOverlappingBoxesNoCrossLeakage)
        try test("Privacy Mosaic handles selection edges, full-image coverage, and overshooting crops", testPrivacyMosaicEdgeFullCoverAndOvershoot)
        try test("Privacy Mosaic preserves vertical orientation, visible texture on white, and seed lifecycle", testPrivacyMosaicOrientationTextureAndSeedLifecycle)
        try test("filled shape overlay preview matches final export", testFilledOverlayAndExportRendering)
        try test("vector glow clips safely at screenshot edges", testGlowAtScreenshotEdges)
        try test("text typography supports English, Chinese, and mixed content", testTextTypographyAndFallback)
        try test("text layout handles empty, single-line, and explicit newlines", testTextLayoutVariants)
        try test("text editor and renderer share TextKit bounds without soft wrapping", testTextEditorMatchesRenderer)
        try test("text bounds, hit testing, and rendering cover the same glyph area", testTextBoundsHitTestingAndRendering)
        try test("text re-edit layout and undo redo preserve typography state", testTextReEditAndUndoRedo)
        try test("export preserves exact pixel resolution across 1x, 1.5x, and 2x base images", testExportPreservesBaseImagePixelResolutionAcrossDPIs)
        try test("overshooting multi-monitor crops keep background unstretched and annotations aligned", testOvershootCropAlignmentAndHighlightCanvas)

        print("AnnotationTests: \(testCount) tests passed")
    }

    private static func testToolGroupsAndCycling() throws {
        try expect(AnnotationTool.toolbarGroups.count == 7, "top-level annotation slot count changed")
        try expect(AnnotationTool.toolbarGroups[1] == [.arrow, .line], "Arrow/Line group is wrong")
        try expect(AnnotationTool.toolbarGroups[2] == [.rectangle, .circle], "Rectangle/Circle group is wrong")
        try expect(AnnotationTool.toolbarGroups[5] == [.mosaic], "Mosaic should have its own toolbar slot")
        try expect(AnnotationTool.toolbarGroups[6] == [.highlight], "Highlight should have its own toolbar slot")
        try expect(AnnotationTool.highlight.displayName == "Highlight  H", "Highlight did not advertise the H shortcut")

        try expect(AnnotationTool.cycledTool(in: [.arrow, .line], current: nil) == .arrow, "A did not start at Arrow")
        try expect(AnnotationTool.cycledTool(in: [.arrow, .line], current: .arrow) == .line, "A did not advance to Line")
        try expect(AnnotationTool.cycledTool(in: [.arrow, .line], current: .line) == .arrow, "A did not wrap to Arrow")
        try expect(AnnotationTool.cycledTool(in: [.rectangle, .circle], current: .text) == .rectangle, "R did not start at Rectangle")

        let suiteName = "AnnotationTests.toolGroups.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            throw AnnotationTestFailure(message: "could not create isolated tool-group defaults")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let state = AnnotationState(userDefaults: defaults)
        state.currentTool = .arrow
        try expect(state.toolForGroupShortcut([.arrow, .line]) == .line, "active Arrow did not cycle to Line")
        state.currentTool = .line
        state.currentTool = .select
        try expect(state.rememberedTool(in: [.arrow, .line]) == .line, "Select reset the visible group member to Arrow")
        try expect(state.toolForGroupShortcut([.arrow, .line]) == .line, "A did not restore remembered Line from Select")
        state.currentTool = .circle
        state.currentTool = .select
        try expect(state.rememberedTool(in: [.rectangle, .circle]) == .circle, "Select reset the visible group member to Rectangle")
    }

    private static func testGroupedToolPersistence() throws {
        let suiteName = "AnnotationTests.toolPersistence.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            throw AnnotationTestFailure(message: "could not create isolated persistence defaults")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let firstState = AnnotationState(userDefaults: defaults)
        firstState.currentTool = .line
        firstState.currentTool = .circle
        firstState.currentTool = .select

        let restoredState = AnnotationState(userDefaults: defaults)
        try expect(restoredState.rememberedTool(in: [.arrow, .line]) == .line, "Line preference was not restored")
        try expect(restoredState.rememberedTool(in: [.rectangle, .circle]) == .circle, "Circle preference was not restored")
    }

    private static func testToolbarMenuPlacement() throws {
        let overlayBounds = NSRect(x: 0, y: 0, width: 900, height: 700)
        let menuSize = NSSize(width: 190, height: 68)

        let lowerTrigger = NSRect(x: 420, y: 80, width: 12, height: 26)
        let above = ToolbarMenuLayout.frame(triggerFrame: lowerTrigger, menuSize: menuSize, in: overlayBounds)
        try expect(above.minY == lowerTrigger.maxY + ToolbarMenuLayout.gap, "toolbar menu did not prefer the space above")
        try expect(!above.intersects(lowerTrigger), "toolbar menu covered its lower trigger")

        let upperTrigger = NSRect(x: 420, y: 660, width: 12, height: 26)
        let below = ToolbarMenuLayout.frame(triggerFrame: upperTrigger, menuSize: menuSize, in: overlayBounds)
        try expect(below.maxY == upperTrigger.minY - ToolbarMenuLayout.gap, "toolbar menu did not fall back below near the top edge")
        try expect(!below.intersects(upperTrigger), "toolbar menu covered its upper trigger")

        let rightEdgeTrigger = NSRect(x: 888, y: 80, width: 12, height: 26)
        let clamped = ToolbarMenuLayout.frame(triggerFrame: rightEdgeTrigger, menuSize: menuSize, in: overlayBounds)
        try expect(clamped.maxX <= overlayBounds.maxX - ToolbarMenuLayout.margin, "toolbar menu escaped the right screen edge")
        try expect(clamped.minX >= overlayBounds.minX + ToolbarMenuLayout.margin, "toolbar menu escaped the left screen edge")
    }

    private static func testSecondaryPanelPlacement() throws {
        let overlayBounds = NSRect(x: 0, y: 0, width: 1_000, height: 700)
        let selection = NSRect(x: 200, y: 200, width: 500, height: 300)
        let panelSize = NSSize(width: 190, height: 28)

        let lowerBar = NSRect(x: 460, y: 158, width: 240, height: 30)
        let belowSelection = SecondaryPanelLayout.frame(
            barFrame: lowerBar,
            selectionRect: selection,
            panelSize: panelSize,
            in: overlayBounds
        )
        try expect(!belowSelection.intersects(selection), "property panel covered the image above a lower toolbar")
        try expect(belowSelection.maxY <= lowerBar.minY - SecondaryPanelLayout.gap, "property panel did not continue below the lower toolbar")

        let upperBar = NSRect(x: 460, y: 512, width: 240, height: 30)
        let aboveSelection = SecondaryPanelLayout.frame(
            barFrame: upperBar,
            selectionRect: selection,
            panelSize: panelSize,
            in: overlayBounds
        )
        try expect(!aboveSelection.intersects(selection), "property panel covered the image below an upper toolbar")
        try expect(aboveSelection.minY >= upperBar.maxY + SecondaryPanelLayout.gap, "property panel did not continue above the upper toolbar")

        let edgeSelection = NSRect(x: 200, y: 40, width: 500, height: 300)
        let edgeBar = NSRect(x: 460, y: 4, width: 240, height: 30)
        let sideFallback = SecondaryPanelLayout.frame(
            barFrame: edgeBar,
            selectionRect: edgeSelection,
            panelSize: panelSize,
            in: overlayBounds
        )
        try expect(!sideFallback.intersects(edgeSelection), "property panel covered the image near the screen edge")
        try expect(overlayBounds.insetBy(dx: SecondaryPanelLayout.margin, dy: SecondaryPanelLayout.margin).contains(sideFallback), "property panel escaped the overlay bounds")
    }

    private static func testToolbarMenuShortcutContrast() throws {
        guard let color = ToolbarMenuItem.shortcutTextColor.usingColorSpace(.deviceRGB) else {
            throw AnnotationTestFailure(message: "could not resolve toolbar shortcut color")
        }
        try expect(color.brightnessComponent < 0.6, "toolbar shortcut is too light for the fixed light menu surface")
        try expect(color.alphaComponent == 1, "toolbar shortcut contrast was reduced by transparency")
    }

    private static func testToolbarMenuItemHitTesting() throws {
        let menu = NSView(frame: NSRect(x: 100, y: 100, width: 154, height: 68))
        let upperItem = ToolbarMenuItem(
            frame: NSRect(x: 4, y: 34, width: 146, height: 30),
            tool: .rectangle,
            isSelected: false
        )
        menu.addSubview(upperItem)

        let pointInsideUpperRow = NSPoint(x: 20, y: 49)
        try expect(upperItem.hitTest(pointInsideUpperRow) === upperItem, "upper toolbar row missed a valid click")
        try expect(upperItem.hitTest(NSPoint(x: 20, y: 20)) == nil, "upper toolbar row captured a lower-row click")
    }

    private static func testLineGeometry() throws {
        let line = element(.line, from: NSPoint(x: 10, y: 20), to: NSPoint(x: 90, y: 20), strokeWidth: 3)
        try expect(line.hasRenderableGeometry, "valid Line was rejected")
        try expect(line.hitTest(point: NSPoint(x: 50, y: 23)), "Line missed a nearby point")
        try expect(!line.hitTest(point: NSPoint(x: 50, y: 40)), "Line hit a distant point")
        try expect(line.hitTestResizeHandle(point: NSPoint(x: 10, y: 20)) == .startPoint, "Line start handle is missing")
        try expect(line.hitTestResizeHandle(point: NSPoint(x: 90, y: 20)) == .endPoint, "Line end handle is missing")

        line.applyResize(handle: .endPoint, to: NSPoint(x: 80, y: 60))
        try expect(line.endPoint == NSPoint(x: 80, y: 60), "Line end handle did not resize")
        let tiny = element(.line, from: .zero, to: NSPoint(x: 2, y: 2))
        try expect(!tiny.hasRenderableGeometry, "tiny Line should not be committed")
    }

    private static func testCircleGeometry() throws {
        let circle = element(.circle, from: NSPoint(x: 90, y: 70), to: NSPoint(x: 10, y: 10), strokeWidth: 2)
        try expect(circle.normalizedRect == NSRect(x: 10, y: 10, width: 80, height: 60), "Circle drag box was not normalized")
        try expect(circle.hitTest(point: NSPoint(x: 50, y: 70)), "Circle missed its top border")
        try expect(circle.hitTest(point: NSPoint(x: 90, y: 40)), "Circle missed its right border")
        try expect(!circle.hitTest(point: NSPoint(x: 50, y: 40)), "Circle incorrectly hit its interior")
        try expect(!circle.hitTest(point: NSPoint(x: 95, y: 75)), "Circle incorrectly hit outside its ellipse")
        try expect(circle.hasRenderableGeometry, "valid Circle was rejected")
        try expect(!element(.circle, from: .zero, to: NSPoint(x: 20, y: 2)).hasRenderableGeometry, "flat Circle should not be committed")
    }

    private static func testShapeFillPreferenceAndCompatibility() throws {
        let suiteName = "AnnotationTests.shapeFillPreference.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            throw AnnotationTestFailure(message: "could not create isolated shape-fill defaults")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let state = AnnotationState(userDefaults: defaults)
        try expect(!state.shapeFillEnabled, "shape Fill should default off")

        let legacyRectangle = element(.rectangle, from: NSPoint(x: 10, y: 10), to: NSPoint(x: 60, y: 50))
        try expect(!legacyRectangle.isFilled, "legacy element initializer did not default to outline-only")
        try expect(!legacyRectangle.copy().isFilled, "copy changed a legacy unfilled element")

        state.currentTool = .rectangle
        state.setFillEnabled(true)
        let rectangle = state.makeElement(
            tool: .rectangle,
            color: .systemRed,
            strokeWidth: 3,
            startPoint: NSPoint(x: 10, y: 10),
            endPoint: NSPoint(x: 60, y: 50)
        )
        try expect(rectangle.isFilled, "Rectangle did not snapshot the shared Fill preference")

        state.currentTool = .select
        state.currentTool = .text
        let circle = state.makeElement(
            tool: .circle,
            color: .systemBlue,
            strokeWidth: 3,
            startPoint: NSPoint(x: 15, y: 15),
            endPoint: NSPoint(x: 65, y: 55)
        )
        try expect(state.shapeFillEnabled && circle.isFilled, "switching tools overwrote the shared shape Fill preference")

        let line = state.makeElement(
            tool: .line,
            color: .systemBlue,
            strokeWidth: 3,
            startPoint: .zero,
            endPoint: NSPoint(x: 50, y: 0)
        )
        try expect(!line.isFilled, "shared shape Fill leaked into a non-shape element")

        state.setFillEnabled(false)
        try expect(rectangle.isFilled && circle.isFilled, "changing the tool preference rewrote existing element snapshots")
        state.elements = [legacyRectangle]
        state.setFillEnabled(true, for: legacyRectangle)
        try expect(legacyRectangle.isFilled, "selected legacy element could not enable Fill")
        try expect(!state.shapeFillEnabled, "editing an existing element overwrote the tool Fill preference")

        state.setFillEnabled(true)
        let restoredState = AnnotationState(userDefaults: defaults)
        try expect(restoredState.shapeFillEnabled, "shared shape Fill preference was not persisted")
    }

    private static func testShapeFillHitTesting() throws {
        let rectangle = element(.rectangle, from: NSPoint(x: 10, y: 10), to: NSPoint(x: 90, y: 70), strokeWidth: 3)
        try expect(rectangle.hitTest(point: NSPoint(x: 50, y: 10)), "unfilled Rectangle missed its border")
        try expect(!rectangle.hitTest(point: NSPoint(x: 50, y: 40)), "unfilled Rectangle hit its interior")
        rectangle.isFilled = true
        try expect(rectangle.hitTest(point: NSPoint(x: 50, y: 40)), "filled Rectangle missed its interior")

        let circle = element(.circle, from: NSPoint(x: 10, y: 10), to: NSPoint(x: 90, y: 70), strokeWidth: 3)
        try expect(!circle.hitTest(point: NSPoint(x: 50, y: 40)), "unfilled Circle hit its interior")
        circle.isFilled = true
        try expect(circle.hitTest(point: NSPoint(x: 50, y: 40)), "filled Circle missed its interior")
        try expect(!circle.hitTest(point: NSPoint(x: 12, y: 68)), "filled Circle hit a corner outside the ellipse")
    }

    private static func testMosaicEffectState() throws {
        let suiteName = "AnnotationTests.mosaicEffect.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            throw AnnotationTestFailure(message: "could not create isolated Mosaic effect defaults")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let state = AnnotationState(userDefaults: defaults)
        try expect(state.mosaicEffect == .blur, "new/default Mosaic effect should be Blur")

        state.setMosaicEffect(.blur)
        let blurred = state.makeElement(
            tool: .mosaic,
            color: .clear,
            strokeWidth: 12,
            startPoint: NSPoint(x: 10, y: 10),
            endPoint: NSPoint(x: 70, y: 50)
        )
        try expect(blurred.mosaicEffect == .blur, "new Mosaic element did not snapshot Blur mode")
        try expect(blurred.copy().mosaicEffect == .blur, "copy dropped the Mosaic effect")

        state.setMosaicEffect(.mosaic)
        try expect(blurred.mosaicEffect == .blur, "changing the tool preference rewrote an existing element")

        state.elements = [blurred]
        state.setMosaicEffect(.mosaic, for: blurred)
        try expect(blurred.mosaicEffect == .mosaic, "selected Mosaic element did not switch effects")
        state.undo()
        try expect(state.elements[0].mosaicEffect == .blur, "Mosaic effect undo did not restore Blur")
        state.redo()
        try expect(state.elements[0].mosaicEffect == .mosaic, "Mosaic effect redo did not restore pixelation")

        state.setMosaicEffect(.blur)
        let restoredState = AnnotationState(userDefaults: defaults)
        try expect(restoredState.mosaicEffect == .blur, "Mosaic effect preference was not persisted")
    }

    private static func testBoxResizeHandles() throws {
        let circle = element(.circle, from: NSPoint(x: 10, y: 10), to: NSPoint(x: 50, y: 40), strokeWidth: 4)
        try expect(circle.selectionIndicatorRect == NSRect(x: 8, y: 8, width: 44, height: 34), "Circle frame missed its painted outer edge")
        try expect(circle.hitTestResizeHandle(point: NSPoint(x: 8, y: 42)) == .topLeft, "Circle top-left handle is not on its outer edge")
        try expect(circle.hitTestResizeHandle(point: NSPoint(x: 52, y: 8)) == .bottomRight, "Circle bottom-right handle is not on its outer edge")
        circle.applyResize(handle: .topRight, to: NSPoint(x: 72, y: 62))
        try expect(circle.normalizedRect == NSRect(x: 10, y: 10, width: 60, height: 50), "Circle outer-edge resize mapped to the wrong centerline")

        let highlight = element(.highlight, from: NSPoint(x: 10, y: 10), to: NSPoint(x: 50, y: 40))
        try expect(highlight.hitTestResizeHandle(point: NSPoint(x: 10, y: 40)) == .topLeft, "Highlight top-left handle is missing")
        try expect(highlight.hitTestResizeHandle(point: NSPoint(x: 50, y: 10)) == .bottomRight, "Highlight bottom-right handle is missing")
        highlight.applyResize(handle: .topRight, to: NSPoint(x: 70, y: 60))
        try expect(highlight.normalizedRect == NSRect(x: 10, y: 10, width: 60, height: 50), "Highlight corner resize is wrong")

        let highlightHitTarget = element(.highlight, from: NSPoint(x: 20, y: 20), to: NSPoint(x: 60, y: 50))
        try expect(highlightHitTarget.hitTest(point: NSPoint(x: 40, y: 35)), "Highlight focus area was not selectable")
        try expect(!highlightHitTarget.hitTest(point: NSPoint(x: 10, y: 10)), "Highlight outside mask should not capture hit testing")
    }

    private static func testResizableSelectionBounds() throws {
        for tool in [AnnotationTool.arrow, .line, .mosaic, .highlight] {
            let annotation = element(tool, from: NSPoint(x: 20, y: 18), to: NSPoint(x: 80, y: 62), strokeWidth: 6)
            try expect(
                annotation.selectionIndicatorRect == annotation.normalizedRect,
                "\(tool)'s visible selection frame has extra padding"
            )
        }

        for tool in [AnnotationTool.rectangle, .circle] {
            let annotation = element(tool, from: NSPoint(x: 20, y: 18), to: NSPoint(x: 80, y: 62), strokeWidth: 6)
            let expectedOuterEdge = annotation.normalizedRect.insetBy(dx: -3, dy: -3)
            try expect(
                annotation.selectionIndicatorRect == expectedOuterEdge,
                "\(tool)'s visible selection frame did not enclose its outer stroke edge"
            )
            try expect(
                annotation.hitTestResizeHandle(point: NSPoint(x: expectedOuterEdge.minX, y: expectedOuterEdge.maxY)) == .topLeft,
                "\(tool)'s resizer is not aligned with its visible frame"
            )
        }

        let mosaic = element(.mosaic, from: NSPoint(x: 20, y: 18), to: NSPoint(x: 80, y: 62), strokeWidth: 6)

        // Handle hit testing keeps its independent 8pt radius even though the
        // visible frame is exactly the authored rectangle.
        try expect(
            mosaic.hitTestResizeHandle(point: NSPoint(x: 15, y: 62)) == .topLeft,
            "Mosaic resize handle lost its hit tolerance"
        )
        try expect(
            mosaic.selectionIndicatorRect.minX == 20,
            "Mosaic handle tolerance leaked into the visible selection frame"
        )

        let canvasSize = NSSize(width: 100, height: 80)
        let sourceImage = makeSolidImage(size: canvasSize, color: .clear)
        let selectedRendering = makeSolidImage(size: canvasSize, color: .clear)
        selectedRendering.lockFocus()
        if let context = NSGraphicsContext.current {
            AnnotationRenderer.draw(
                element: mosaic,
                in: context,
                selectionOrigin: .zero,
                isSelected: true,
                mosaicSource: AnnotationMosaicSource(
                    image: sourceImage,
                    selectionOriginInImage: .zero
                ),
                selectionSize: canvasSize
            )
        }
        selectedRendering.unlockFocus()

        var bluePixelsAtOldPadding = 0
        var bluePixelsAtActualEdge = 0
        for y in stride(from: CGFloat(28), through: 52, by: 1) {
            if isSelectionBlue(try color(in: selectedRendering, at: NSPoint(x: 14, y: y))) {
                bluePixelsAtOldPadding += 1
            }
            if isSelectionBlue(try color(in: selectedRendering, at: NSPoint(x: 20, y: y))) {
                bluePixelsAtActualEdge += 1
            }
        }
        try expect(bluePixelsAtOldPadding == 0, "Mosaic still rendered a selection line at the old padded edge")
        try expect(bluePixelsAtActualEdge > 0, "Mosaic did not render its selection line on the pixel edge")
    }

    private static func testStateOperations() throws {
        let state = AnnotationState()
        let line = element(.line, from: NSPoint(x: 10, y: 20), to: NSPoint(x: 80, y: 20))
        let circle = element(.circle, from: NSPoint(x: 20, y: 20), to: NSPoint(x: 70, y: 60))
        state.elements = [line, circle]

        state.selectedElementId = line.id
        state.duplicateSelected()
        try expect(state.elements.count == 3, "Line duplicate was not added")
        try expect(state.selectedElement?.tool == .line, "Line duplicate did not preserve its type")
        try expect(state.selectedElement?.id != line.id, "Line duplicate reused identity")
        try expect(state.selectedElement?.startPoint == NSPoint(x: 25, y: 5), "Line duplicate offset changed")
        state.undo()
        try expect(state.elements.count == 2, "duplicate undo failed")
        state.redo()
        try expect(state.elements.count == 3, "duplicate redo failed")

        let moved = state.elements[1]
        let oldStart = moved.startPoint
        moved.move(dx: 7, dy: -3)
        try expect(moved.startPoint == NSPoint(x: oldStart.x + 7, y: oldStart.y - 3), "Circle move failed")

        let highlight = element(.highlight, from: NSPoint(x: 5, y: 5), to: NSPoint(x: 50, y: 40))
        state.elements.append(highlight)
        state.selectedElementId = highlight.id
        let beforeCount = state.elements.count
        state.duplicateSelected()
        try expect(state.elements.count == beforeCount, "singular Highlight was duplicated")
    }

    private static func testShapeFillStateOperations() throws {
        let state = AnnotationState()
        let original = element(.rectangle, from: NSPoint(x: 20, y: 20), to: NSPoint(x: 80, y: 60))
        original.isFilled = true
        try expect(original.copy().isFilled, "element copy dropped Fill")

        state.elements = [original]
        state.selectedElementId = original.id
        state.duplicateSelected()
        try expect(state.elements.count == 2, "filled Rectangle was not duplicated")
        try expect(state.selectedElement?.isFilled == true, "duplicate dropped Fill")

        state.undo()
        try expect(state.elements.count == 1 && state.elements[0].isFilled, "duplicate undo lost the filled original")
        state.redo()
        try expect(state.elements.count == 2 && state.elements.allSatisfy { $0.isFilled }, "duplicate redo lost Fill")

        let edited = state.elements[0]
        state.selectedElementId = edited.id
        state.setFillEnabled(false, for: edited)
        try expect(!edited.isFilled, "selected element Fill edit was not applied")
        state.undo()
        try expect(state.elements[0].isFilled, "Fill undo did not restore the element snapshot")
        state.redo()
        try expect(!state.elements[0].isFilled, "Fill redo did not restore the edited value")
    }

    private static func testLineAndCircleRendering() throws {
        let size = NSSize(width: 100, height: 80)
        let transparent = makeSolidImage(size: size, color: .clear)

        let line = element(.line, from: NSPoint(x: 10, y: 40), to: NSPoint(x: 90, y: 40), strokeWidth: 4)
        line.color = .systemRed
        let lineImage = AnnotationRenderer.renderAnnotationsOntoImage(
            baseImage: transparent,
            annotations: [line]
        )
        let lineCenter = try color(in: lineImage, at: NSPoint(x: 50, y: 40))
        let lineHeadArea = try color(in: lineImage, at: NSPoint(x: 80, y: 50))
        try expect(lineCenter.alphaComponent > 0.5, "Line center was not rendered")
        try expect(lineHeadArea.alphaComponent < 0.1, "Line rendered an Arrow-style head")

        let circle = element(.circle, from: NSPoint(x: 20, y: 15), to: NSPoint(x: 80, y: 65), strokeWidth: 4)
        circle.color = .systemBlue
        let circleImage = AnnotationRenderer.renderAnnotationsOntoImage(
            baseImage: transparent,
            annotations: [circle]
        )
        let circleBorder = try color(in: circleImage, at: NSPoint(x: 50, y: 64))
        let circleCenter = try color(in: circleImage, at: NSPoint(x: 50, y: 40))
        try expect(circleBorder.alphaComponent > 0.2, "Circle border was not rendered")
        try expect(circleCenter.alphaComponent < 0.1, "Circle interior was filled")
    }

    private static func testFilledShapeRendering() throws {
        let size = NSSize(width: 110, height: 90)
        let fillColor = NSColor(deviceRed: 0.16, green: 0.68, blue: 0.34, alpha: 0.62)
        let expected = makeSolidImage(size: size, color: fillColor)
        let expectedColor = try color(in: expected, at: NSPoint(x: 55, y: 45))

        for tool in [AnnotationTool.rectangle, .circle] {
            let shape = element(tool, from: NSPoint(x: 20, y: 15), to: NSPoint(x: 90, y: 75), strokeWidth: 4)
            shape.color = fillColor
            shape.isFilled = true
            let rendered = renderExport(shape, size: size)
            let center = try color(in: rendered, at: NSPoint(x: 55, y: 45))
            let border = try color(in: rendered, at: NSPoint(x: 55, y: 75))
            let glow = try color(in: rendered, at: NSPoint(x: 55, y: 79))
            let outside = try color(in: rendered, at: NSPoint(x: 5, y: 5))

            try expect(colorsMatch(center, expectedColor, tolerance: 0.02), "\(tool) fill did not use the border color")
            try expect(colorsMatch(border, expectedColor, tolerance: 0.02), "\(tool) border changed when Fill was enabled")
            try expect(glow.alphaComponent > 0.005 && glow.alphaComponent < 0.30, "\(tool) glow changed when Fill was enabled")
            try expect(outside.alphaComponent < 0.001, "\(tool) fill escaped its shape")

            // Walk from the original border toward the center. Fill and border
            // are the same color, so no transparent antialiasing seam may
            // appear where those regions used to meet.
            for x in stride(from: 22, through: 55, by: 1) {
                let sample = try color(in: rendered, at: NSPoint(x: CGFloat(x), y: 45))
                try expect(
                    sample.alphaComponent >= expectedColor.alphaComponent - 0.03,
                    "\(tool) left a gap between Fill and border at x=\(x)"
                )
            }
        }
    }

    private static func testHighlightRendering() throws {
        try expect(AnnotationRenderer.highlightOutsideOpacity != AnnotationRenderer.highlightInsideOpacity, "Highlight alpha values were coupled")
        try expect(AnnotationRenderer.highlightOutsideOpacity > AnnotationRenderer.highlightInsideOpacity, "outside dim is not stronger than inside lift")

        let size = NSSize(width: 100, height: 80)
        let gray = NSColor(deviceWhite: 0.4, alpha: 1)
        let base = makeSolidImage(size: size, color: gray)
        let highlight = element(.highlight, from: NSPoint(x: 30, y: 20), to: NSPoint(x: 70, y: 60))
        let rendered = AnnotationRenderer.renderAnnotationsOntoImage(
            baseImage: base,
            annotations: [highlight]
        )

        let outside = try color(in: rendered, at: NSPoint(x: 10, y: 10)).brightnessComponent
        let inside = try color(in: rendered, at: NSPoint(x: 50, y: 40)).brightnessComponent
        try expect(outside < 0.3, "Highlight outside was not visibly dimmed: \(outside)")
        try expect(inside > 0.42, "Highlight focus was not lightly lifted: \(inside)")
        try expect(inside - outside > 0.2, "Highlight did not create enough focus contrast")
    }

    private static func testGlowStyleAndBounds() throws {
        let vectorTools: [AnnotationTool] = [.arrow, .line, .rectangle, .circle, .marker]
        for tool in vectorTools {
            try expect(AnnotationGlowStyle.style(for: tool, strokeWidth: 3) != nil, "\(tool) did not opt into the shared glow style")
        }

        for tool in [AnnotationTool.select, .text, .mosaic, .highlight] {
            try expect(AnnotationGlowStyle.style(for: tool, strokeWidth: 3) == nil, "\(tool) unexpectedly opted into vector glow")
        }

        let thin = try requireGlowStyle(for: .line, strokeWidth: 1)
        let thick = try requireGlowStyle(for: .line, strokeWidth: 12)
        try expect(thick.blurRadius > thin.blurRadius, "glow radius did not scale with stroke width")
        try expect(thick.opacity > thin.opacity, "glow intensity did not scale with stroke width")
        try expect(thin.opacity >= 0.40, "glow baseline became too weak")
        try expect(thick.opacity <= 0.52, "glow opacity is no longer restrained")

        let rectangle = element(.rectangle, from: NSPoint(x: 20, y: 20), to: NSPoint(x: 80, y: 60), strokeWidth: 4)
        let rectangleStyle = try requireGlowStyle(for: .rectangle, strokeWidth: rectangle.strokeWidth)
        let requiredOutset = rectangle.strokeWidth / 2 + rectangleStyle.drawingOutset
        try expect(rectangle.boundingRect.minX <= rectangle.normalizedRect.minX - requiredOutset, "rectangle bounds clip the glow on the left")
        try expect(rectangle.boundingRect.maxY >= rectangle.normalizedRect.maxY + requiredOutset, "rectangle bounds clip the glow on top")

        let shortThickArrow = element(.arrow, from: NSPoint(x: 50, y: 50), to: NSPoint(x: 55, y: 50), strokeWidth: 20)
        guard let arrowDrawingBounds = AnnotationRenderer.vectorDrawingBounds(for: shortThickArrow) else {
            throw AnnotationTestFailure(message: "could not calculate Arrow drawing bounds")
        }
        try expect(shortThickArrow.boundingRect.contains(arrowDrawingBounds), "short Arrow bounds clip its head or glow")

        let marker = element(.marker, from: NSPoint(x: 50, y: 50), to: NSPoint(x: 50, y: 50), strokeWidth: 8)
        guard let markerDrawingBounds = AnnotationRenderer.vectorDrawingBounds(for: marker) else {
            throw AnnotationTestFailure(message: "could not calculate Marker drawing bounds")
        }
        try expect(marker.boundingRect.contains(markerDrawingBounds), "Marker bounds clip its glow")

        let mosaic = element(.mosaic, from: NSPoint(x: 20, y: 20), to: NSPoint(x: 80, y: 60), strokeWidth: 4)
        try expect(mosaic.boundingRect == mosaic.normalizedRect.insetBy(dx: -4, dy: -4), "non-glowing Mosaic bounds changed")
    }

    private static func testVectorGlowRendering() throws {
        let size = NSSize(width: 120, height: 100)
        let samples: [(AnnotationTool, NSPoint, NSPoint, NSPoint, NSPoint)] = [
            (.arrow, NSPoint(x: 25, y: 50), NSPoint(x: 95, y: 50), NSPoint(x: 55, y: 50), NSPoint(x: 55, y: 54)),
            (.line, NSPoint(x: 25, y: 50), NSPoint(x: 95, y: 50), NSPoint(x: 55, y: 50), NSPoint(x: 55, y: 54)),
            (.rectangle, NSPoint(x: 25, y: 20), NSPoint(x: 95, y: 80), NSPoint(x: 55, y: 20), NSPoint(x: 55, y: 16)),
            (.circle, NSPoint(x: 25, y: 20), NSPoint(x: 95, y: 80), NSPoint(x: 60, y: 80), NSPoint(x: 60, y: 84)),
            (.marker, NSPoint(x: 60, y: 50), NSPoint(x: 60, y: 50), NSPoint(x: 60, y: 50), NSPoint(x: 75, y: 50))
        ]

        for (tool, start, end, bodyPoint, glowPoint) in samples {
            let strokeWidth: CGFloat = tool == .marker ? 8 : 4
            let annotation = element(tool, from: start, to: end, strokeWidth: strokeWidth)
            annotation.markerNumber = 1
            annotation.color = .systemRed
            let rendered = renderExport(annotation, size: size)
            let body = try color(in: rendered, at: bodyPoint)
            let glow = try color(in: rendered, at: glowPoint)
            let far = try color(in: rendered, at: NSPoint(x: 5, y: 5))

            try expect(body.alphaComponent > 0.9, "\(tool) body was not rendered sharply")
            try expect(glow.alphaComponent > 0.005, "\(tool) edge glow was not visible")
            try expect(glow.alphaComponent < 0.30, "\(tool) edge glow is too heavy")
            try expect(far.alphaComponent < 0.001, "\(tool) glow polluted a distant pixel")
        }
    }

    private static func testGlowPreservesBodyColorAndAlpha() throws {
        let size = NSSize(width: 100, height: 80)
        let annotation = element(.line, from: NSPoint(x: 15, y: 40), to: NSPoint(x: 85, y: 40), strokeWidth: 6)
        annotation.color = NSColor(deviceRed: 0.18, green: 0.72, blue: 0.36, alpha: 0.62)

        let rendered = renderExport(annotation, size: size)
        let body = try color(in: rendered, at: NSPoint(x: 50, y: 40))
        let colorReference = makeSolidImage(size: size, color: annotation.color)
        let expected = try color(in: colorReference, at: NSPoint(x: 50, y: 40))

        try expect(abs(body.redComponent - expected.redComponent) < 0.02, "glow changed the body red component: \(body.redComponent) vs \(expected.redComponent)")
        try expect(abs(body.greenComponent - expected.greenComponent) < 0.02, "glow changed the body green component: \(body.greenComponent) vs \(expected.greenComponent)")
        try expect(abs(body.blueComponent - expected.blueComponent) < 0.02, "glow changed the body blue component: \(body.blueComponent) vs \(expected.blueComponent)")
        try expect(abs(body.alphaComponent - expected.alphaComponent) < 0.02, "glow changed the body alpha: \(body.alphaComponent) vs \(expected.alphaComponent)")
    }

    private static func testOverlayAndExportRendering() throws {
        let size = NSSize(width: 110, height: 90)
        let annotation = element(.rectangle, from: NSPoint(x: 25, y: 20), to: NSPoint(x: 85, y: 70), strokeWidth: 4)
        annotation.color = .systemRed

        let overlay = renderDirect(annotation, size: size, isSelected: false)
        let exported = renderExport(annotation, size: size)
        for point in [NSPoint(x: 55, y: 20), NSPoint(x: 55, y: 15), NSPoint(x: 5, y: 5)] {
            let overlayColor = try color(in: overlay, at: point)
            let exportColor = try color(in: exported, at: point)
            try expect(colorsMatch(overlayColor, exportColor, tolerance: 0.01), "overlay/export rendering diverged at \(point)")
        }

        let selectedOverlay = renderDirect(annotation, size: size, isSelected: true)
        let overlaySelectionPixels = try countSelectionBluePixels(in: selectedOverlay)
        let exportSelectionPixels = try countSelectionBluePixels(in: exported)
        try expect(overlaySelectionPixels > 0, "selected overlay did not render its editing UI")
        try expect(exportSelectionPixels == 0, "selection box or resize handles leaked into export")
    }

    private static func testMosaicFrozenSourceAlignment() throws {
        let screenshotSize = NSSize(width: 120, height: 100)
        let selectionRect = NSRect(x: 42, y: 31, width: 52, height: 40)
        let outsideColor = NSColor(deviceRed: 0.86, green: 0.12, blue: 0.08, alpha: 1)
        let selectionColor = NSColor(deviceRed: 0.08, green: 0.28, blue: 0.88, alpha: 1)

        let screenshot = makeSolidImage(size: screenshotSize, color: outsideColor)
        screenshot.lockFocus()
        selectionColor.setFill()
        NSBezierPath(rect: selectionRect).fill()
        screenshot.unlockFocus()

        let baseImage = makeSolidImage(size: selectionRect.size, color: selectionColor)
        let mosaic = element(
            .mosaic,
            from: NSPoint(x: 9, y: 7),
            to: NSPoint(x: 39, y: 29),
            strokeWidth: 5
        )

        let overlay = makeSolidImage(size: screenshotSize, color: .clear)
        overlay.lockFocus()
        if let context = NSGraphicsContext.current {
            AnnotationRenderer.draw(
                element: mosaic,
                in: context,
                selectionOrigin: selectionRect.origin,
                isSelected: false,
                mosaicSource: AnnotationMosaicSource(
                    image: screenshot,
                    selectionOriginInImage: selectionRect.origin
                ),
                selectionSize: selectionRect.size
            )
        }
        overlay.unlockFocus()

        let exported = AnnotationRenderer.renderAnnotationsOntoImage(
            baseImage: baseImage,
            annotations: [mosaic]
        )
        // `color(in:at:)` indexes NSBitmapImageRep with top-down Y, while selectionRect
        // and annotation points use AppKit bottom-up Y.
        let localAppKit = NSPoint(x: 24, y: 18)
        let exportSample = NSPoint(
            x: localAppKit.x,
            y: selectionRect.height - localAppKit.y
        )
        let overlaySample = NSPoint(
            x: selectionRect.origin.x + localAppKit.x,
            y: screenshotSize.height - (selectionRect.origin.y + localAppKit.y)
        )
        let previewColor = try color(in: overlay, at: overlaySample)
        let exportColor = try color(in: exported, at: exportSample)
        let expectedColor = try color(in: baseImage, at: exportSample)

        try expect(
            colorsMatch(previewColor, expectedColor, tolerance: 0.16) &&
                previewColor.blueComponent > previewColor.redComponent * 2.5,
            "Mosaic preview sampled outside the frozen selection: \(previewColor)"
        )
        try expect(
            colorsMatch(exportColor, expectedColor, tolerance: 0.16) &&
                exportColor.blueComponent > exportColor.redComponent * 2.5,
            "Mosaic export sampled screen-local pixels instead of the frozen selection: \(exportColor)"
        )
        try expect(
            colorsMatch(previewColor, exportColor, tolerance: 0.01),
            "Mosaic preview and export used different frozen pixels"
        )
    }

    private static func testGaussianBlurRendering() throws {
        let size = NSSize(width: 100, height: 60)
        let base = makeSolidImage(size: size, color: .black)
        base.lockFocus()
        NSColor.white.setFill()
        NSBezierPath(rect: NSRect(x: 50, y: 0, width: 50, height: 60)).fill()
        base.unlockFocus()

        let blur = element(
            .mosaic,
            from: NSPoint(x: 10, y: 10),
            to: NSPoint(x: 90, y: 50),
            strokeWidth: 20
        )
        blur.mosaicEffect = .blur
        let rendered = AnnotationRenderer.renderAnnotationsOntoImage(
            baseImage: base,
            annotations: [blur]
        )

        let dark = try color(in: rendered, at: NSPoint(x: 20, y: 30)).brightnessComponent
        let transitionLeft = try color(in: rendered, at: NSPoint(x: 48, y: 30)).brightnessComponent
        let transitionRight = try color(in: rendered, at: NSPoint(x: 52, y: 30)).brightnessComponent
        let light = try color(in: rendered, at: NSPoint(x: 80, y: 30)).brightnessComponent

        try expect(dark < 0.12, "Blur contaminated pixels far from the edge: \(dark)")
        try expect(light > 0.88, "Blur darkened pixels far from the edge: \(light)")
        try expect(transitionLeft > 0.15 && transitionLeft < 0.65, "Blur did not soften the dark side: \(transitionLeft)")
        try expect(transitionRight > 0.35 && transitionRight < 0.85, "Blur did not soften the light side: \(transitionRight)")
        try expect(transitionRight > transitionLeft, "Blur transition is not directionally smooth")
    }

    private static func testPrivacyMosaicMissingSource() throws {
        let size = NSSize(width: 60, height: 40)
        let reference = makeBitmapImage(pointSize: size, scale: 2) { size in
            NSColor.magenta.setFill()
            NSRect(origin: .zero, size: size).fill()
        }
        let original = try color(in: reference, at: NSPoint(x: 4, y: 4))
        for effect in MosaicEffect.allCases {
            let box = element(.mosaic, from: NSPoint(x: 10, y: 10), to: NSPoint(x: 50, y: 30), strokeWidth: 5)
            box.mosaicEffect = effect
            let image = makeBitmapImage(pointSize: size, scale: 2) { size in
                NSColor.magenta.setFill()
                NSRect(origin: .zero, size: size).fill()
                if let context = NSGraphicsContext.current {
                    AnnotationRenderer.draw(element: box, in: context, selectionOrigin: .zero, isSelected: false)
                }
            }
            let inside = try color(in: image, at: NSPoint(x: 30, y: 20))
            let outside = try color(in: image, at: NSPoint(x: 4, y: 4))
            try expect(inside.alphaComponent == 1 && inside.saturationComponent < 0.05, "missing opaque cover")
            try expect(!colorsMatch(inside, original, tolerance: 0.1), "fallback left source visible")
            try expect(colorsMatch(outside, original, tolerance: 0.001), "fallback covered pixels outside the box")
        }
    }

    private static func testPrivacyMosaicZeroInteriorLeakage() throws {
        let size = NSSize(width: 140, height: 90)
        let cleanWhite = makeBitmapImage(pointSize: size, scale: 2.0) { s in
            NSColor.white.setFill()
            NSBezierPath(rect: NSRect(origin: .zero, size: s)).fill()
        }
        let secretWhite = makeBitmapImage(pointSize: size, scale: 2.0) { s in
            NSColor.white.setFill()
            NSBezierPath(rect: NSRect(origin: .zero, size: s)).fill()
            // Fill the covered interior with high-contrast text and neon shapes.
            let secretRect = NSRect(x: 24, y: 24, width: 90, height: 40)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: secretRect).addClip()
            NSColor.magenta.setFill()
            NSBezierPath(rect: secretRect).fill()
            let attrs: [NSAttributedString.Key: Any] = [
                .font: SafeFont.system(ofSize: 12, weight: .bold),
                .foregroundColor: NSColor.black
            ]
            ("SECRET 9876" as NSString).draw(at: NSPoint(x: 26, y: 36), withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
        }

        let rectPairs: [(NSPoint, NSPoint)] = [
            (NSPoint(x: 22, y: 22), NSPoint(x: 118, y: 68)),
            (NSPoint(x: 21.6, y: 21.6), NSPoint(x: 118.4, y: 68.4))
        ]

        for effect in MosaicEffect.allCases {
            for strength in [CGFloat(1), 5, 12, 20] {
                for (start, end) in rectPairs {
                    let box = AnnotationElement(
                        tool: .mosaic,
                        color: .black,
                        strokeWidth: strength,
                        startPoint: start,
                        endPoint: end,
                        mosaicEffect: effect,
                        mosaicSeed: 0x0123_4567_89AB_CDEF
                    )
                    let outClean = AnnotationRenderer.renderAnnotationsOntoImage(baseImage: cleanWhite, annotations: [box])
                    let outSecret = AnnotationRenderer.renderAnnotationsOntoImage(baseImage: secretWhite, annotations: [box])
                    let diff = try countDifferingPixels(outClean, outSecret)
                    try expect(
                        diff == 0,
                        "Privacy \(effect.rawValue) leaked interior pixels at strength \(Int(strength)) (\(start)..\(end)): \(diff) differing pixels"
                    )
                }
            }
        }
    }

    private static func testPrivacyMosaicOverlappingBoxesNoCrossLeakage() throws {
        let size = NSSize(width: 180, height: 90)
        let baseClean = makeBitmapImage(pointSize: size, scale: 2.0) { s in
            NSColor(calibratedRed: 0.94, green: 0.96, blue: 0.98, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(origin: .zero, size: s)).fill()
        }
        let baseSecrets = makeBitmapImage(pointSize: size, scale: 2.0) { s in
            NSColor(calibratedRed: 0.94, green: 0.96, blue: 0.98, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(origin: .zero, size: s)).fill()
            // Secret 1 strictly inside box A; Secret 2 strictly inside box B (including overlap zone).
            NSColor.red.setFill()
            NSBezierPath(rect: NSRect(x: 24, y: 24, width: 64, height: 42)).fill()
            NSColor.green.setFill()
            NSBezierPath(rect: NSRect(x: 88, y: 24, width: 68, height: 42)).fill()
        }

        for effect in MosaicEffect.allCases {
            // Overlapping boxes (A: 20..100, B: 80..160)
            let boxA = AnnotationElement(
                tool: .mosaic,
                color: .black,
                strokeWidth: 16,
                startPoint: NSPoint(x: 20, y: 20),
                endPoint: NSPoint(x: 100, y: 70),
                mosaicEffect: effect,
                mosaicSeed: 0xAAAA_1111_2222_3333
            )
            let boxB = AnnotationElement(
                tool: .mosaic,
                color: .black,
                strokeWidth: 16,
                startPoint: NSPoint(x: 80, y: 20),
                endPoint: NSPoint(x: 160, y: 70),
                mosaicEffect: effect,
                mosaicSeed: 0xBBBB_4444_5555_6666
            )
            let outClean = AnnotationRenderer.renderAnnotationsOntoImage(baseImage: baseClean, annotations: [boxA, boxB])
            let outSecrets = AnnotationRenderer.renderAnnotationsOntoImage(baseImage: baseSecrets, annotations: [boxA, boxB])
            let overlapDiff = try countDifferingPixels(outClean, outSecrets)
            try expect(
                overlapDiff == 0,
                "Overlapping \(effect.rawValue) boxes cross-leaked hidden pixels: \(overlapDiff) differing pixels"
            )

            // Edge-touching boxes (C: 20..90, D: 90..160)
            let boxC = AnnotationElement(
                tool: .mosaic,
                color: .black,
                strokeWidth: 16,
                startPoint: NSPoint(x: 20, y: 20),
                endPoint: NSPoint(x: 90, y: 70),
                mosaicEffect: effect,
                mosaicSeed: 0xCCCC_7777_8888_9999
            )
            let boxD = AnnotationElement(
                tool: .mosaic,
                color: .black,
                strokeWidth: 16,
                startPoint: NSPoint(x: 90, y: 20),
                endPoint: NSPoint(x: 160, y: 70),
                mosaicEffect: effect,
                mosaicSeed: 0xDDDD_0000_1111_2222
            )
            let touchClean = AnnotationRenderer.renderAnnotationsOntoImage(baseImage: baseClean, annotations: [boxC, boxD])
            let touchSecrets = AnnotationRenderer.renderAnnotationsOntoImage(baseImage: baseSecrets, annotations: [boxC, boxD])
            let touchDiff = try countDifferingPixels(touchClean, touchSecrets)
            try expect(
                touchDiff == 0,
                "Adjacent \(effect.rawValue) boxes cross-leaked hidden pixels: \(touchDiff) differing pixels"
            )
        }
    }

    private static func testPrivacyMosaicEdgeFullCoverAndOvershoot() throws {
        // 1. Edge-touching box: overlay preview must ignore contrasting red pixels outside selectionRect
        //    so preview and cropped export match bit-for-bit.
        let screenshotSize = NSSize(width: 120, height: 100)
        let selectionRect = NSRect(x: 30, y: 20, width: 60, height: 50)
        let screenshot = makeBitmapImage(pointSize: screenshotSize, scale: 1.0) { s in
            NSColor(calibratedRed: 0.9, green: 0.1, blue: 0.1, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(origin: .zero, size: s)).fill()
            NSColor(calibratedRed: 0.1, green: 0.35, blue: 0.85, alpha: 1).setFill()
            NSBezierPath(rect: selectionRect).fill()
        }
        let croppedBase = makeBitmapImage(pointSize: selectionRect.size, scale: 1.0) { s in
            NSColor(calibratedRed: 0.1, green: 0.35, blue: 0.85, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(origin: .zero, size: s)).fill()
        }
        let edgeBox = AnnotationElement(
            tool: .mosaic,
            color: .black,
            strokeWidth: 12,
            startPoint: NSPoint(x: 0, y: 0),
            endPoint: NSPoint(x: 30, y: 25),
            mosaicEffect: .blur,
            mosaicSeed: 0x1357_2468_ABCD_EF01
        )
        let overlay = makeBitmapImage(pointSize: screenshotSize, scale: 1.0) { _ in
            if let ctx = NSGraphicsContext.current {
                AnnotationRenderer.draw(
                    element: edgeBox,
                    in: ctx,
                    selectionOrigin: selectionRect.origin,
                    isSelected: false,
                    mosaicSource: AnnotationMosaicSource(
                        image: screenshot,
                        selectionOriginInImage: selectionRect.origin,
                        selectionBoundsInImage: selectionRect,
                        excludedLocalRects: [edgeBox.normalizedRect]
                    ),
                    selectionSize: selectionRect.size
                )
            }
        }
        let exported = AnnotationRenderer.renderAnnotationsOntoImage(baseImage: croppedBase, annotations: [edgeBox])
        // Sample both center and 2px from the bottom-left selection edge (AppKit bottom-up -> top-down Y).
        for localPt in [NSPoint(x: 12, y: 12), NSPoint(x: 2, y: 2)] {
            let previewPt = NSPoint(
                x: selectionRect.origin.x + localPt.x,
                y: screenshotSize.height - (selectionRect.origin.y + localPt.y)
            )
            let exportPt = NSPoint(
                x: localPt.x,
                y: selectionRect.height - localPt.y
            )
            let previewCol = try color(in: overlay, at: previewPt)
            let exportCol = try color(in: exported, at: exportPt)
            try expect(
                colorsMatch(previewCol, exportCol, tolerance: 0.01),
                "Edge-touching preview diverged from export at \(localPt): preview=\(previewCol) export=\(exportCol)"
            )
            try expect(
                previewCol.blueComponent > previewCol.redComponent * 2.0,
                "Edge-touching blur was contaminated by red pixels outside selection at \(localPt): \(previewCol)"
            )
        }

        // 2. Full-image coverage (zero exterior pixels) must still leak 0 interior pixels.
        let fullBlack = makeBitmapImage(pointSize: NSSize(width: 60, height: 40), scale: 1.0) { s in
            NSColor.black.setFill()
            NSBezierPath(rect: NSRect(origin: .zero, size: s)).fill()
        }
        let fullYellow = makeBitmapImage(pointSize: NSSize(width: 60, height: 40), scale: 1.0) { s in
            NSColor.yellow.setFill()
            NSBezierPath(rect: NSRect(origin: .zero, size: s)).fill()
        }
        for effect in MosaicEffect.allCases {
            let fullBox = AnnotationElement(
                tool: .mosaic,
                color: .black,
                strokeWidth: 16,
                startPoint: .zero,
                endPoint: NSPoint(x: 60, y: 40),
                mosaicEffect: effect,
                mosaicSeed: 0x9988_7766_5544_3322
            )
            let outBlack = AnnotationRenderer.renderAnnotationsOntoImage(baseImage: fullBlack, annotations: [fullBox])
            let outYellow = AnnotationRenderer.renderAnnotationsOntoImage(baseImage: fullYellow, annotations: [fullBox])
            let diff = try countDifferingPixels(outBlack, outYellow)
            try expect(diff == 0, "Full-image \(effect.rawValue) fell back to reading interior pixels: \(diff)")
        }

        // 3. Overshooting multi-monitor export with negative annotationOrigin (-60, 0):
        //    a mosaic box at selection-local x=200..260 maps to baseImage x=140..200 and
        //    must render cleanly without clipping or leaking hidden interior pixels.
        let overshootClean = makeBitmapImage(pointSize: NSSize(width: 240, height: 120), scale: 1.0) { s in
            NSColor.white.setFill()
            NSBezierPath(rect: NSRect(origin: .zero, size: s)).fill()
        }
        let overshootSecret = makeBitmapImage(pointSize: NSSize(width: 240, height: 120), scale: 1.0) { s in
            NSColor.white.setFill()
            NSBezierPath(rect: NSRect(origin: .zero, size: s)).fill()
            NSColor.systemRed.setFill()
            NSBezierPath(rect: NSRect(x: 144, y: 34, width: 52, height: 52)).fill()
        }
        let overshootBox = AnnotationElement(
            tool: .mosaic,
            color: .black,
            strokeWidth: 16,
            startPoint: NSPoint(x: 200, y: 30),
            endPoint: NSPoint(x: 260, y: 90),
            mosaicEffect: .mosaic,
            mosaicSeed: 0xFACE_B00C_1234_5678
        )
        let outOverClean = AnnotationRenderer.renderAnnotationsOntoImage(
            baseImage: overshootClean,
            annotations: [overshootBox],
            annotationOrigin: NSPoint(x: -60, y: 0)
        )
        let outOverSecret = AnnotationRenderer.renderAnnotationsOntoImage(
            baseImage: overshootSecret,
            annotations: [overshootBox],
            annotationOrigin: NSPoint(x: -60, y: 0)
        )
        let overDiff = try countDifferingPixels(outOverClean, outOverSecret)
        try expect(overDiff == 0, "Overshooting multi-monitor mosaic missed or leaked pixels: \(overDiff)")
    }

    private static func testPrivacyMosaicOrientationTextureAndSeedLifecycle() throws {
        // 1. Vertical orientation check: top half red, bottom half blue (AppKit bottom-left).
        let size = NSSize(width: 100, height: 100)
        let splitVertical = makeBitmapImage(pointSize: size, scale: 1.0) { _ in
            NSColor(calibratedRed: 0.08, green: 0.20, blue: 0.90, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: 100, height: 50)).fill()
            NSColor(calibratedRed: 0.90, green: 0.12, blue: 0.12, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 50, width: 100, height: 50)).fill()
        }
        for effect in MosaicEffect.allCases {
            let box = AnnotationElement(
                tool: .mosaic,
                color: .black,
                strokeWidth: 16,
                startPoint: NSPoint(x: 20, y: 20),
                endPoint: NSPoint(x: 80, y: 80),
                mosaicEffect: effect,
                mosaicSeed: 0x2222_3333_4444_5555
            )
            let rendered = AnnotationRenderer.renderAnnotationsOntoImage(baseImage: splitVertical, annotations: [box])
            // Note: color(in:at:) uses CG bitmap top-left y (y=25 is near top -> red, y=75 is near bottom -> blue).
            let topSample = try color(in: rendered, at: NSPoint(x: 50, y: 28))
            let bottomSample = try color(in: rendered, at: NSPoint(x: 50, y: 72))
            try expect(
                topSample.redComponent > topSample.blueComponent * 2.0,
                "Vertical orientation inverted at top for \(effect.rawValue): \(topSample)"
            )
            try expect(
                bottomSample.blueComponent > bottomSample.redComponent * 2.0,
                "Vertical orientation inverted at bottom for \(effect.rawValue): \(bottomSample)"
            )
        }

        // 2. Uniform white background should still render visible texture (not blank pure white).
        let whiteImg = makeBitmapImage(pointSize: NSSize(width: 120, height: 60), scale: 1.0) { s in
            NSColor.white.setFill()
            NSBezierPath(rect: NSRect(origin: .zero, size: s)).fill()
        }
        for effect in MosaicEffect.allCases {
            let box = AnnotationElement(
                tool: .mosaic,
                color: .black,
                strokeWidth: 16,
                startPoint: NSPoint(x: 15, y: 15),
                endPoint: NSPoint(x: 105, y: 45),
                mosaicEffect: effect,
                mosaicSeed: 0x7777_8888_9999_AAAA
            )
            let rendered = AnnotationRenderer.renderAnnotationsOntoImage(baseImage: whiteImg, annotations: [box])
            var minLum: CGFloat = 1.0
            var maxLum: CGFloat = 0.0
            for x in stride(from: 20, through: 100, by: 5) {
                let c = try color(in: rendered, at: NSPoint(x: CGFloat(x), y: 30))
                let lum = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
                minLum = min(minLum, lum)
                maxLum = max(maxLum, lum)
            }
            try expect(
                minLum < 0.96,
                "\(effect.rawValue) on uniform white produced an invisible flat fill (minLum=\(minLum))"
            )
            try expect(
                (maxLum - minLum) > 0.01,
                "\(effect.rawValue) on uniform white lacked tonal variation (span=\(maxLum - minLum))"
            )
        }

        // 3. Seed lifecycle: copy() preserves seed for undo/redo; duplicateSelected() mints a new seed.
        let suiteName = "AnnotationTests.mosaicSeed.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            throw AnnotationTestFailure(message: "could not create isolated defaults")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let state = AnnotationState(userDefaults: defaults)
        let orig = state.makeElement(
            tool: .mosaic,
            color: .black,
            strokeWidth: 20,
            startPoint: NSPoint(x: 10, y: 10),
            endPoint: NSPoint(x: 60, y: 40)
        )
        try expect(orig.copy().mosaicSeed == orig.mosaicSeed, "copy() changed mosaicSeed")
        state.elements = [orig]
        state.selectedElementId = orig.id
        state.duplicateSelected()
        try expect(state.elements.count == 2, "duplicateSelected() did not append element")
        try expect(state.elements[1].mosaicSeed != orig.mosaicSeed, "duplicateSelected() reused the same mosaicSeed")
    }

    private static func testFilledOverlayAndExportRendering() throws {
        let size = NSSize(width: 110, height: 90)
        for tool in [AnnotationTool.rectangle, .circle] {
            let annotation = element(tool, from: NSPoint(x: 25, y: 20), to: NSPoint(x: 85, y: 70), strokeWidth: 4)
            annotation.color = .systemPurple
            annotation.isFilled = true

            let overlay = renderDirect(annotation, size: size, isSelected: false)
            let exported = renderExport(annotation, size: size)
            let points = [
                NSPoint(x: 55, y: 45),
                NSPoint(x: 55, y: 70),
                NSPoint(x: 55, y: 75),
                NSPoint(x: 5, y: 5)
            ]
            for point in points {
                let overlayColor = try color(in: overlay, at: point)
                let exportColor = try color(in: exported, at: point)
                try expect(colorsMatch(overlayColor, exportColor, tolerance: 0.01), "filled \(tool) overlay/export rendering diverged at \(point)")
            }

            let selectedOverlay = renderDirect(annotation, size: size, isSelected: true)
            let overlaySelectionPixels = try countSelectionBluePixels(in: selectedOverlay)
            let exportSelectionPixels = try countSelectionBluePixels(in: exported)
            try expect(overlaySelectionPixels > 0, "filled \(tool) selection UI disappeared")
            try expect(exportSelectionPixels == 0, "filled \(tool) selection UI leaked into export")
        }
    }

    private static func testGlowAtScreenshotEdges() throws {
        let size = NSSize(width: 50, height: 40)
        let edgeElements = [
            element(.arrow, from: NSPoint(x: 0, y: 1), to: NSPoint(x: 35, y: 1), strokeWidth: 4),
            element(.line, from: NSPoint(x: -5, y: 20), to: NSPoint(x: 30, y: 20), strokeWidth: 4),
            element(.rectangle, from: NSPoint(x: -4, y: -3), to: NSPoint(x: 30, y: 25), strokeWidth: 4),
            element(.circle, from: NSPoint(x: 25, y: 15), to: NSPoint(x: 54, y: 43), strokeWidth: 4)
        ]

        let transparent = makeSolidImage(size: size, color: .clear)
        let rendered = AnnotationRenderer.renderAnnotationsOntoImage(
            baseImage: transparent,
            annotations: edgeElements
        )
        try expect(rendered.size == size, "edge rendering changed the output dimensions")
        let visiblePixels = try countVisiblePixels(in: rendered)
        try expect(visiblePixels > 0, "edge-clipped vectors did not render")
    }

    private static func testTextTypographyAndFallback() throws {
        let fontSize: CGFloat = 16
        let font = AnnotationTextLayout.font(ofSize: fontSize)
        try expect(font.fontName == AnnotationTextLayout.primaryFontName, "text did not use the Avenir Next primary face")

        let english = AnnotationTextLayout.layout(text: "Readable English", fontSize: fontSize, color: .black)
        let chinese = AnnotationTextLayout.layout(text: "清晰中文标注", fontSize: fontSize, color: .black)
        let mixed = AnnotationTextLayout.layout(text: "Snipshot 截图标注 2026", fontSize: fontSize, color: .black)

        for (name, layout) in [("English", english), ("Chinese", chinese), ("mixed", mixed)] {
            try expect(layout.usedRect.width > 0 && layout.usedRect.height > 0, "\(name) text did not produce layout bounds")
            try expect(layout.lineFragmentCount == 1, "\(name) text unexpectedly wrapped")
            try expect(layout.layoutManager.numberOfGlyphs > 0, "\(name) text did not resolve renderable glyphs")
        }
        try expect(mixed.usedRect.width > chinese.usedRect.width, "mixed fallback layout lost its Latin run")
    }

    private static func testTextLayoutVariants() throws {
        let fontSize: CGFloat = 16
        let empty = AnnotationTextLayout.layout(text: "", fontSize: fontSize, color: .systemRed)
        try expect(empty.usedRect == .zero, "empty text should have zero final bounds")
        try expect(empty.lineFragmentCount == 0, "empty text should not create a rendered line")

        let single = AnnotationTextLayout.layout(text: "Single line 单行", fontSize: fontSize, color: .systemRed)
        let multiline = AnnotationTextLayout.layout(
            text: "First line 第一行\nSecond line 第二行",
            fontSize: fontSize,
            color: .systemRed
        )
        try expect(single.lineFragmentCount == 1, "single-line text created multiple fragments")
        try expect(multiline.lineFragmentCount == 2, "explicit newline was not preserved")
        try expect(multiline.usedRect.height > single.usedRect.height, "explicit newline did not increase text height")

        let longestExplicitLine = max(
            AnnotationTextLayout.layout(text: "First line 第一行", fontSize: fontSize, color: .systemRed).usedRect.width,
            AnnotationTextLayout.layout(text: "Second line 第二行", fontSize: fontSize, color: .systemRed).usedRect.width
        )
        try expect(approximatelyEqual(multiline.usedRect.width, longestExplicitLine), "multiline width did not match its longest explicit line")
    }

    private static func testTextEditorMatchesRenderer() throws {
        let fontSize: CGFloat = 16
        let text = "A long English 中文 mixed annotation near the old wrapping boundary"
        let finalLayout = AnnotationTextLayout.layout(text: text, fontSize: fontSize, color: .systemBlue)
        try expect(finalLayout.usedRect.width > 80, "long-text fixture did not cross the editor boundary")
        try expect(finalLayout.lineFragmentCount == 1, "unconstrained final layout soft-wrapped")

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 80, height: 20))
        AnnotationTextLayout.configure(
            textView: textView,
            text: text,
            fontSize: fontSize,
            color: .systemBlue
        )
        let editorUsedRect = AnnotationTextLayout.usedRect(in: textView)
        try expect(approximatelyEqual(editorUsedRect, finalLayout.usedRect), "editor and final TextKit usedRect differ")
        try expect(editorUsedRect.width > 80, "editor wrapped instead of expanding horizontally")

        let topLeft = NSPoint(x: 35, y: 140)
        let editorFrame = AnnotationTextLayout.frame(topLeft: topLeft, size: editorUsedRect.size)
        let finalBounds = AnnotationTextLayout.boundingRect(
            text: text,
            fontSize: fontSize,
            color: .systemBlue,
            topLeft: topLeft
        )
        try expect(approximatelyEqual(editorFrame, finalBounds), "editor frame and final bounds do not share the same top-left anchor")
    }

    private static func testTextBoundsHitTestingAndRendering() throws {
        let text = element(.text, from: NSPoint(x: 18, y: 92), to: .zero, strokeWidth: 4)
        text.text = "Bounds 边界\nHit test 命中"
        text.color = .systemPurple
        let bounds = text.boundingRect
        try expect(bounds.width > 0 && bounds.height > 0, "text element did not expose layout bounds")
        try expect(text.hitTest(point: NSPoint(x: bounds.midX, y: bounds.midY)), "text missed a point inside rendered bounds")
        try expect(!text.hitTest(point: NSPoint(x: bounds.maxX + 2, y: bounds.midY)), "text hit outside its rendered width")
        try expect(!text.hitTest(point: NSPoint(x: bounds.midX, y: bounds.minY - 2)), "text hit below its rendered height")

        let imageSize = NSSize(width: 240, height: 120)
        let transparent = makeSolidImage(size: imageSize, color: .clear)
        let rendered = AnnotationRenderer.renderAnnotationsOntoImage(
            baseImage: transparent,
            annotations: [text]
        )
        let inkBounds = try nonTransparentBounds(in: rendered)
        try expect(!inkBounds.isNull && inkBounds.width > 0 && inkBounds.height > 0, "mixed text did not render visible pixels")
        try expect(inkBounds.minX >= bounds.minX - 1, "text rendered left of its selection bounds: ink=\(inkBounds), layout=\(bounds)")
        try expect(inkBounds.maxX <= bounds.maxX + 1, "text rendered right of its selection bounds: ink=\(inkBounds), layout=\(bounds)")
        try expect(inkBounds.minY >= bounds.minY - 1, "text rendered below its selection bounds: ink=\(inkBounds), layout=\(bounds)")
        try expect(inkBounds.maxY <= bounds.maxY + 1, "text rendered above its selection bounds: ink=\(inkBounds), layout=\(bounds)")
    }

    private static func testTextReEditAndUndoRedo() throws {
        let original = element(.text, from: NSPoint(x: 42, y: 96), to: .zero, strokeWidth: 4)
        original.text = "Re-edit 重编辑\nkeeps layout"
        original.color = .systemOrange

        let firstLayout = AnnotationTextLayout.layout(
            text: original.text,
            fontSize: AnnotationTextLayout.fontSize(forStrokeWidth: original.strokeWidth),
            color: original.color
        )
        let reEditView = NSTextView(frame: NSRect(origin: .zero, size: firstLayout.size))
        AnnotationTextLayout.configure(
            textView: reEditView,
            text: original.text,
            fontSize: AnnotationTextLayout.fontSize(forStrokeWidth: original.strokeWidth),
            color: original.color
        )
        let reEditLayout = AnnotationTextLayout.usedRect(in: reEditView)
        try expect(approximatelyEqual(firstLayout.usedRect, reEditLayout), "re-entering edit mode changed text layout")

        let state = AnnotationState()
        state.elements = [original]
        state.pushUndo()
        original.text = "Changed 已修改\nwith explicit line"
        original.startPoint = NSPoint(x: 60, y: 88)
        original.strokeWidth = 5
        original.color = .systemGreen
        let changedBounds = original.boundingRect

        state.undo()
        guard let undone = state.elements.first else {
            throw AnnotationTestFailure(message: "text undo removed the element")
        }
        try expect(undone.text == "Re-edit 重编辑\nkeeps layout", "text undo did not restore content")
        try expect(undone.startPoint == NSPoint(x: 42, y: 96), "text undo did not restore position")
        try expect(undone.strokeWidth == 4, "text undo did not restore size")
        try expect(undone.color.isEqual(to: NSColor.systemOrange), "text undo did not restore color")

        state.redo()
        guard let redone = state.elements.first else {
            throw AnnotationTestFailure(message: "text redo removed the element")
        }
        try expect(redone.text == "Changed 已修改\nwith explicit line", "text redo did not restore content")
        try expect(redone.startPoint == NSPoint(x: 60, y: 88), "text redo did not restore position")
        try expect(redone.strokeWidth == 5, "text redo did not restore size")
        try expect(redone.color.isEqual(to: NSColor.systemGreen), "text redo did not restore color")
        try expect(approximatelyEqual(redone.boundingRect, changedBounds), "redo changed the committed text bounds")
    }

    private static func make8BitCGImage(
        pixelWidth: Int,
        pixelHeight: Int,
        pointSize: NSSize,
        draw: (CGContext) -> Void
    ) throws -> NSImage {
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw AnnotationTestFailure(message: "could not create 8-bit CGContext")
        }
        ctx.scaleBy(
            x: CGFloat(pixelWidth) / pointSize.width,
            y: CGFloat(pixelHeight) / pointSize.height
        )
        draw(ctx)
        guard let cg = ctx.makeImage() else {
            throw AnnotationTestFailure(message: "could not create CGImage from CGContext")
        }
        return NSImage(cgImage: cg, size: pointSize)
    }

    private static func testExportPreservesBaseImagePixelResolutionAcrossDPIs() throws {
        let pointSize = NSSize(width: 120, height: 80)
        let rect = element(.rectangle, from: NSPoint(x: 20, y: 15), to: NSPoint(x: 100, y: 65), strokeWidth: 4)
        rect.color = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)

        for (scale, pw, ph) in [(1.0, 120, 80), (1.5, 180, 120), (2.0, 240, 160)] as [(CGFloat, Int, Int)] {
            let base = try make8BitCGImage(pixelWidth: pw, pixelHeight: ph, pointSize: pointSize) { ctx in
                ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
                ctx.fill(CGRect(origin: .zero, size: pointSize))
            }
            let exported = AnnotationRenderer.renderAnnotationsOntoImage(baseImage: base, annotations: [rect])
            guard let outCG = exported.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                throw AnnotationTestFailure(message: "exported image had no CGImage at scale \(scale)")
            }
            try expect(
                outCG.width == pw && outCG.height == ph,
                "scale \(scale) changed pixel dimensions from \(pw)x\(ph) to \(outCG.width)x\(outCG.height)"
            )
            try expect(
                outCG.bitsPerComponent == 8,
                "8-bit screenshot export unexpectedly changed bitsPerComponent to \(outCG.bitsPerComponent)"
            )
            try expect(
                approximatelyEqual(exported.size, pointSize),
                "scale \(scale) changed point size to \(exported.size)"
            )

            // Verify the red rectangle borders landed at exact x=20 and x=100.
            let leftBorder = try color(in: exported, at: NSPoint(x: 20, y: 40))
            let rightBorder = try color(in: exported, at: NSPoint(x: 100, y: 40))
            let center = try color(in: exported, at: NSPoint(x: 60, y: 40))
            try expect(leftBorder.redComponent > 0.8 && leftBorder.greenComponent < 0.2, "left border missing at scale \(scale)")
            try expect(rightBorder.redComponent > 0.8 && rightBorder.greenComponent < 0.2, "right border missing at scale \(scale)")
            try expect(center.redComponent > 0.9 && center.greenComponent > 0.9 && center.blueComponent > 0.9, "interior not white at scale \(scale)")
        }
    }

    private static func testOvershootCropAlignmentAndHighlightCanvas() throws {
        let viewBounds = NSRect(x: 0, y: 0, width: 400, height: 200)
        let screenshot = try make8BitCGImage(pixelWidth: 800, pixelHeight: 400, pointSize: viewBounds.size) { ctx in
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(viewBounds)
            // Target column 1 (for right-edge overshoot): screen X [320, 360]
            ctx.setFillColor(CGColor(srgbRed: 0.1, green: 0.8, blue: 0.2, alpha: 1))
            ctx.fill(CGRect(x: 320, y: 40, width: 40, height: 120))
            // Target column 2 (for left-edge overshoot): screen X [120, 160]
            ctx.fill(CGRect(x: 120, y: 40, width: 40, height: 120))
        }
        guard let cgScreenshot = screenshot.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw AnnotationTestFailure(message: "missing cgScreenshot")
        }

        // Case A: Right-edge multi-monitor overshoot (exact Slack bug repro)
        let rightSelection = NSRect(x: 40, y: 20, width: 480, height: 160) // overshoots 400 by 120pt
        let rightBox = element(.rectangle, from: NSPoint(x: 280, y: 20), to: NSPoint(x: 320, y: 140), strokeWidth: 4)
        rightBox.color = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)

        guard let rightPlan = SelectionGeometry.cropPlan(
            selectionRect: rightSelection,
            viewBounds: viewBounds,
            pixelWidth: cgScreenshot.width,
            pixelHeight: cgScreenshot.height
        ), let rightCroppedCG = cgScreenshot.cropping(to: rightPlan.pixelRect) else {
            throw AnnotationTestFailure(message: "right-overshoot cropPlan failed")
        }
        let rightBase = NSImage(cgImage: rightCroppedCG, size: rightPlan.pointRect.size)
        let rightExport = AnnotationRenderer.renderAnnotationsOntoImage(
            baseImage: rightBase,
            annotations: [rightBox],
            annotationOrigin: rightPlan.annotationOrigin
        )
        guard let rightOutCG = rightExport.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw AnnotationTestFailure(message: "right export missing CGImage")
        }
        try expect(
            rightOutCG.width == 720 && rightOutCG.height == 320,
            "right-overshoot export had wrong pixels: \(rightOutCG.width)x\(rightOutCG.height)"
        )
        try expect(
            approximatelyEqual(rightExport.size, NSSize(width: 360, height: 160)),
            "right-overshoot export stretched point size: \(rightExport.size)"
        )
        // Red borders stay aligned with screen X 320/360 -> output X 280/320, green column fills output X 300.
        let rightLeftEdge = try color(in: rightExport, at: NSPoint(x: 280, y: 80))
        let rightRightEdge = try color(in: rightExport, at: NSPoint(x: 320, y: 80))
        let rightColumnCenter = try color(in: rightExport, at: NSPoint(x: 300, y: 80))
        try expect(rightLeftEdge.redComponent > 0.8 && rightLeftEdge.greenComponent < 0.2, "right-overshoot left border shifted off x=280")
        try expect(rightRightEdge.redComponent > 0.8 && rightRightEdge.greenComponent < 0.2, "right-overshoot right border shifted off x=320")
        try expect(rightColumnCenter.greenComponent > 0.65 && rightColumnCenter.redComponent < 0.25, "green target column stretched away from x=300")

        // Case B: Left-edge multi-monitor overshoot (non-zero annotationOrigin)
        let leftSelection = NSRect(x: -60, y: 20, width: 300, height: 160) // clips 60pt on left
        let leftBox = element(.rectangle, from: NSPoint(x: 180, y: 20), to: NSPoint(x: 220, y: 140), strokeWidth: 4)
        leftBox.color = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        let highlight = element(.highlight, from: NSPoint(x: 180, y: 20), to: NSPoint(x: 220, y: 140))

        guard let leftPlan = SelectionGeometry.cropPlan(
            selectionRect: leftSelection,
            viewBounds: viewBounds,
            pixelWidth: cgScreenshot.width,
            pixelHeight: cgScreenshot.height
        ), let leftCroppedCG = cgScreenshot.cropping(to: leftPlan.pixelRect) else {
            throw AnnotationTestFailure(message: "left-overshoot cropPlan failed")
        }
        let leftBase = NSImage(cgImage: leftCroppedCG, size: leftPlan.pointRect.size)
        let leftExport = AnnotationRenderer.renderAnnotationsOntoImage(
            baseImage: leftBase,
            annotations: [highlight, leftBox],
            annotationOrigin: leftPlan.annotationOrigin
        )
        try expect(
            approximatelyEqual(leftExport.size, NSSize(width: 240, height: 160)),
            "left-overshoot export stretched point size: \(leftExport.size)"
        )
        // Screen X [120, 160] maps directly to output X [120, 160] when left 60pt was clipped.
        let leftBoxLeftEdge = try color(in: leftExport, at: NSPoint(x: 120, y: 80))
        let leftBoxRightEdge = try color(in: leftExport, at: NSPoint(x: 160, y: 80))
        let leftColumnCenter = try color(in: leftExport, at: NSPoint(x: 140, y: 80))
        let farRightDimmed = try color(in: leftExport, at: NSPoint(x: 230, y: 80))
        try expect(leftBoxLeftEdge.redComponent > 0.8 && leftBoxLeftEdge.greenComponent < 0.2, "left-overshoot left border shifted off x=120")
        try expect(leftBoxRightEdge.redComponent > 0.8 && leftBoxRightEdge.greenComponent < 0.2, "left-overshoot right border shifted off x=160")
        try expect(leftColumnCenter.greenComponent > 0.65 && leftColumnCenter.redComponent < 0.25, "left-overshoot green column misaligned")
        // Highlight canvas must cover the rightmost pixels even when annotationOrigin.x < 0.
        try expect(farRightDimmed.redComponent < 0.75, "highlight dimming did not cover the right edge of a left-clipped export")
    }

    private static func element(
        _ tool: AnnotationTool,
        from start: NSPoint,
        to end: NSPoint,
        strokeWidth: CGFloat = 3
    ) -> AnnotationElement {
        AnnotationElement(tool: tool, color: .systemRed, strokeWidth: strokeWidth, startPoint: start, endPoint: end)
    }

    private static func makeSolidImage(size: NSSize, color: NSColor) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        color.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
        image.unlockFocus()
        return image
    }

    private static func makeBitmapImage(
        pointSize: NSSize,
        scale: CGFloat,
        draw: (NSSize) -> Void
    ) -> NSImage {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: max(1, Int((pointSize.width * scale).rounded())),
            pixelsHigh: max(1, Int((pointSize.height * scale).rounded())),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.size = pointSize
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        draw(pointSize)
        NSGraphicsContext.restoreGraphicsState()
        let img = NSImage(size: pointSize)
        img.addRepresentation(rep)
        return img
    }

    private static func countDifferingPixels(_ lhs: NSImage, _ rhs: NSImage) throws -> Int {
        guard let cgA = lhs.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let cgB = rhs.cgImage(forProposedRect: nil, context: nil, hints: nil),
              cgA.width == cgB.width,
              cgA.height == cgB.height else {
            throw AnnotationTestFailure(message: "images have mismatched dimensions for pixel diff")
        }
        let w = cgA.width
        let h = cgA.height
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
            .union(.byteOrder32Big).rawValue
        var bufA = [UInt8](repeating: 0, count: w * h * 4)
        var bufB = [UInt8](repeating: 0, count: w * h * 4)
        bufA.withUnsafeMutableBytes { p in
            if let ctx = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: info) {
                ctx.draw(cgA, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
        }
        bufB.withUnsafeMutableBytes { p in
            if let ctx = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: info) {
                ctx.draw(cgB, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
        }
        var diff = 0
        for i in stride(from: 0, to: bufA.count, by: 4) {
            if bufA[i] != bufB[i] || bufA[i + 1] != bufB[i + 1] ||
               bufA[i + 2] != bufB[i + 2] || bufA[i + 3] != bufB[i + 3] {
                diff += 1
            }
        }
        return diff
    }

    private static func renderExport(_ element: AnnotationElement, size: NSSize) -> NSImage {
        let transparent = makeSolidImage(size: size, color: .clear)
        return AnnotationRenderer.renderAnnotationsOntoImage(
            baseImage: transparent,
            annotations: [element]
        )
    }

    private static func renderDirect(_ element: AnnotationElement, size: NSSize, isSelected: Bool) -> NSImage {
        let image = makeSolidImage(size: size, color: .clear)
        image.lockFocus()
        if let context = NSGraphicsContext.current {
            AnnotationRenderer.draw(
                element: element,
                in: context,
                selectionOrigin: .zero,
                isSelected: isSelected,
                mosaicSource: AnnotationMosaicSource(image: image, selectionOriginInImage: .zero),
                selectionSize: size
            )
        }
        image.unlockFocus()
        return image
    }

    private static func color(in image: NSImage, at point: NSPoint) throws -> NSColor {
        guard let data = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: data) else {
            throw AnnotationTestFailure(message: "could not create bitmap for render assertion")
        }
        let pixelX = min(bitmap.pixelsWide - 1, max(0, Int(point.x / image.size.width * CGFloat(bitmap.pixelsWide))))
        let pixelY = min(bitmap.pixelsHigh - 1, max(0, Int(point.y / image.size.height * CGFloat(bitmap.pixelsHigh))))
        guard let sampled = bitmap.colorAt(x: pixelX, y: pixelY)?.usingColorSpace(.deviceRGB) else {
            throw AnnotationTestFailure(message: "could not sample rendered pixel")
        }
        return sampled
    }

    private static func requireGlowStyle(for tool: AnnotationTool, strokeWidth: CGFloat) throws -> AnnotationGlowStyle {
        guard let style = AnnotationGlowStyle.style(for: tool, strokeWidth: strokeWidth) else {
            throw AnnotationTestFailure(message: "missing glow style for \(tool)")
        }
        return style
    }

    private static func colorsMatch(_ lhs: NSColor, _ rhs: NSColor, tolerance: CGFloat) -> Bool {
        abs(lhs.redComponent - rhs.redComponent) <= tolerance &&
        abs(lhs.greenComponent - rhs.greenComponent) <= tolerance &&
        abs(lhs.blueComponent - rhs.blueComponent) <= tolerance &&
        abs(lhs.alphaComponent - rhs.alphaComponent) <= tolerance
    }

    private static func countSelectionBluePixels(in image: NSImage) throws -> Int {
        try countPixels(in: image, matching: isSelectionBlue)
    }

    private static func isSelectionBlue(_ color: NSColor) -> Bool {
        color.blueComponent > 0.55 &&
            color.blueComponent > color.redComponent * 1.5 &&
            color.alphaComponent > 0.25
    }

    private static func countVisiblePixels(in image: NSImage) throws -> Int {
        try countPixels(in: image) { $0.alphaComponent > 0.01 }
    }

    private static func countPixels(in image: NSImage, matching predicate: (NSColor) -> Bool) throws -> Int {
        guard let data = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: data) else {
            throw AnnotationTestFailure(message: "could not create bitmap for pixel count")
        }

        var count = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), predicate(color) {
                    count += 1
                }
            }
        }
        return count
    }

    private static func nonTransparentBounds(in image: NSImage) throws -> NSRect {
        guard let data = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: data) else {
            throw AnnotationTestFailure(message: "could not create bitmap for alpha-bound assertion")
        }

        var minX = bitmap.pixelsWide
        var minY = bitmap.pixelsHigh
        var maxX = -1
        var maxY = -1
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                if (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.02 {
                    minX = min(minX, x)
                    minY = min(minY, y)
                    maxX = max(maxX, x)
                    maxY = max(maxY, y)
                }
            }
        }
        guard maxX >= minX, maxY >= minY else { return .null }

        let scaleX = image.size.width / CGFloat(bitmap.pixelsWide)
        let scaleY = image.size.height / CGFloat(bitmap.pixelsHigh)
        return NSRect(
            x: CGFloat(minX) * scaleX,
            y: image.size.height - CGFloat(maxY + 1) * scaleY,
            width: CGFloat(maxX - minX + 1) * scaleX,
            height: CGFloat(maxY - minY + 1) * scaleY
        )
    }

    private static func approximatelyEqual(_ lhs: CGFloat, _ rhs: CGFloat, tolerance: CGFloat = 0.01) -> Bool {
        abs(lhs - rhs) <= tolerance
    }

    private static func approximatelyEqual(_ lhs: NSSize, _ rhs: NSSize, tolerance: CGFloat = 0.01) -> Bool {
        approximatelyEqual(lhs.width, rhs.width, tolerance: tolerance) &&
            approximatelyEqual(lhs.height, rhs.height, tolerance: tolerance)
    }

    private static func approximatelyEqual(_ lhs: NSRect, _ rhs: NSRect, tolerance: CGFloat = 0.01) -> Bool {
        approximatelyEqual(lhs.origin.x, rhs.origin.x, tolerance: tolerance) &&
            approximatelyEqual(lhs.origin.y, rhs.origin.y, tolerance: tolerance) &&
            approximatelyEqual(lhs.size.width, rhs.size.width, tolerance: tolerance) &&
            approximatelyEqual(lhs.size.height, rhs.size.height, tolerance: tolerance)
    }

    private static func test(_ name: String, _ body: () throws -> Void) throws {
        do {
            try body()
            testCount += 1
            print("PASS: \(name)")
        } catch {
            throw AnnotationTestFailure(message: "FAIL: \(name): \(error)")
        }
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        if !condition() { throw AnnotationTestFailure(message: message) }
    }
}

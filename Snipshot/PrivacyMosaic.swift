import Cocoa
import Accelerate

/// Synthesizes opaque Mosaic and Blur covers from the visible surroundings.
///
/// Samples come from strips outside the current box, clipped to the selection.
/// A strip may overlap another box; pixels in any marked area are excluded
/// before building the edge profiles and palette.
///
/// For fixed geometry, seed and settings, changing only the hidden content
/// should not affect the generated texture. Visible context is not hidden.
enum PrivacyMosaicRenderer {
    struct Request {
        let sourceImage: CGImage
        let selectionPixelBounds: CGRect
        let coveredPixelRect: CGRect
        let excludedPixelRects: [CGRect]
        let effect: MosaicEffect
        let strength: CGFloat
        let imageScale: CGFloat
        let seed: UInt64
    }

    private struct RGB {
        var r: Double
        var g: Double
        var b: Double

        static let zero = RGB(r: 0, g: 0, b: 0)
        static let neutralFallback = RGB(r: 0.76, g: 0.76, b: 0.76)

        var luminance: Double {
            0.2126 * r + 0.7152 * g + 0.0722 * b
        }

        static func + (lhs: RGB, rhs: RGB) -> RGB {
            RGB(r: lhs.r + rhs.r, g: lhs.g + rhs.g, b: lhs.b + rhs.b)
        }

        static func * (lhs: RGB, rhs: Double) -> RGB {
            RGB(r: lhs.r * rhs, g: lhs.g * rhs, b: lhs.b * rhs)
        }

        static func mix(_ a: RGB, _ b: RGB, t: Double) -> RGB {
            let clamped = min(max(t, 0), 1)
            let inv = 1.0 - clamped
            return RGB(
                r: a.r * inv + b.r * clamped,
                g: a.g * inv + b.g * clamped,
                b: a.b * inv + b.b * clamped
            )
        }
    }

    private struct IntRect {
        let minX: Int
        let minY: Int
        let maxX: Int
        let maxY: Int

        init?(cgRect: CGRect) {
            let integral = cgRect.integral
            let x0 = Int(integral.minX)
            let y0 = Int(integral.minY)
            let x1 = Int(integral.maxX)
            let y1 = Int(integral.maxY)
            guard x1 > x0, y1 > y0 else { return nil }
            self.minX = x0
            self.minY = y0
            self.maxX = x1
            self.maxY = y1
        }

        var width: Int { maxX - minX }
        var height: Int { maxY - minY }
        var cgRect: CGRect { CGRect(x: minX, y: minY, width: width, height: height) }

        @inline(__always)
        func contains(x: Int, y: Int) -> Bool {
            x >= minX && x < maxX && y >= minY && y < maxY
        }
    }

    private struct EdgeProfile {
        let bins: [RGB]
        let valid: [Bool]
        let palette: [RGB]
        let hasData: Bool

        static let empty = EdgeProfile(bins: [], valid: [], palette: [], hasData: false)

        func sample(at t: Double) -> (color: RGB, valid: Bool) {
            guard hasData, !bins.isEmpty else { return (.zero, false) }
            let clamped = min(max(t, 0), 1)
            let pos = clamped * Double(bins.count - 1)
            let i0 = Int(floor(pos))
            let i1 = min(bins.count - 1, i0 + 1)
            let frac = pos - Double(i0)

            let v0 = valid[i0]
            let v1 = valid[i1]
            if v0 && v1 {
                return (RGB.mix(bins[i0], bins[i1], t: frac), true)
            } else if v0 {
                return (bins[i0], true)
            } else if v1 {
                return (bins[i1], true)
            }
            return (.zero, false)
        }
    }

    private struct ExteriorModel {
        let top: EdgeProfile
        let bottom: EdgeProfile
        let left: EdgeProfile
        let right: EdgeProfile
        let meanColor: RGB
        let stdDev: Double
        let hasAnyExterior: Bool

        func baseColor(u: Double, v: Double) -> RGB {
            guard hasAnyExterior else { return .neutralFallback }

            // Inverse-distance boundary interpolation (harmonic-like blending from the
            // four exterior edges). Weight approaches infinity at each edge so the
            // synthesized patch seamlessly matches surrounding pixels at all borders.
            let eps = 0.045
            var sum = RGB.zero
            var weightSum = 0.0

            let topSample = top.sample(at: u)
            if topSample.valid {
                let d = v + eps
                let w = 1.0 / (d * d)
                sum = sum + topSample.color * w
                weightSum += w
            }

            let bottomSample = bottom.sample(at: u)
            if bottomSample.valid {
                let d = (1.0 - v) + eps
                let w = 1.0 / (d * d)
                sum = sum + bottomSample.color * w
                weightSum += w
            }

            let leftSample = left.sample(at: v)
            if leftSample.valid {
                let d = u + eps
                let w = 1.0 / (d * d)
                sum = sum + leftSample.color * w
                weightSum += w
            }

            let rightSample = right.sample(at: v)
            if rightSample.valid {
                let d = (1.0 - u) + eps
                let w = 1.0 / (d * d)
                sum = sum + rightSample.color * w
                weightSum += w
            }

            if weightSum > 0 {
                return sum * (1.0 / weightSum)
            }
            return meanColor
        }

        func nearbyPaletteSample(
            u: Double,
            v: Double,
            edgeRoll: Double,
            indexRoll: Double
        ) -> RGB {
            guard hasAnyExterior else { return .neutralFallback }

            let eps = 0.08
            let wT = top.palette.isEmpty ? 0.0 : 1.0 / ((v + eps) * (v + eps))
            let wB = bottom.palette.isEmpty ? 0.0 : 1.0 / (((1.0 - v) + eps) * ((1.0 - v) + eps))
            let wL = left.palette.isEmpty ? 0.0 : 1.0 / ((u + eps) * (u + eps))
            let wR = right.palette.isEmpty ? 0.0 : 1.0 / (((1.0 - u) + eps) * ((1.0 - u) + eps))
            let total = wT + wB + wL + wR
            guard total > 0 else { return meanColor }

            let pick = edgeRoll * total
            let chosenPalette: [RGB]
            let anchor: Double
            if pick < wT {
                chosenPalette = top.palette
                anchor = u
            } else if pick < wT + wB {
                chosenPalette = bottom.palette
                anchor = u
            } else if pick < wT + wB + wL {
                chosenPalette = left.palette
                anchor = v
            } else {
                chosenPalette = right.palette
                anchor = v
            }

            guard !chosenPalette.isEmpty else { return meanColor }
            // Bias sampling around the corresponding position along the edge while
            // scattering locally so tiles inherit natural surrounding texture.
            let localT = min(max(anchor + (indexRoll - 0.5) * 0.22, 0.0), 1.0)
            let idx = min(chosenPalette.count - 1, max(0, Int(localT * Double(chosenPalette.count))))
            return chosenPalette[idx]
        }
    }

    // MARK: - Public Entry Point

    static func render(_ request: Request) -> CGImage? {
        let imageBounds = CGRect(
            x: 0,
            y: 0,
            width: request.sourceImage.width,
            height: request.sourceImage.height
        )
        let clippedSelection = request.selectionPixelBounds.intersection(imageBounds)
        guard let selectionInt = IntRect(cgRect: clippedSelection) else { return nil }

        let clippedCovered = request.coveredPixelRect.integral.intersection(selectionInt.cgRect)
        guard let coveredInt = IntRect(cgRect: clippedCovered) else { return nil }

        // Build complete integer exclusion list (always includes coveredInt itself).
        var excludedInts: [IntRect] = [coveredInt]
        excludedInts.reserveCapacity(request.excludedPixelRects.count + 1)
        for rect in request.excludedPixelRects {
            if let r = IntRect(cgRect: rect.integral.intersection(imageBounds)) {
                excludedInts.append(r)
            }
        }

        let colorSpace = workingColorSpace(for: request.sourceImage)
        let exterior = buildExteriorModel(
            sourceImage: request.sourceImage,
            selectionBounds: selectionInt,
            covered: coveredInt,
            excluded: excludedInts,
            colorSpace: colorSpace
        )

        let scale = max(1.0, request.imageScale)
        let strength = min(20.0, max(1.0, request.strength))

        switch request.effect {
        case .mosaic:
            return renderMosaic(
                covered: coveredInt,
                exterior: exterior,
                strength: strength,
                imageScale: scale,
                seed: request.seed,
                colorSpace: colorSpace
            )
        case .blur:
            return renderBlur(
                covered: coveredInt,
                exterior: exterior,
                strength: strength,
                imageScale: scale,
                seed: request.seed,
                colorSpace: colorSpace
            )
        }
    }

    // MARK: - Exterior Ring Sampling (Zero Interior Reads)

    private static func buildExteriorModel(
        sourceImage: CGImage,
        selectionBounds: IntRect,
        covered: IntRect,
        excluded: [IntRect],
        colorSpace: CGColorSpace
    ) -> ExteriorModel {
        let minDim = min(covered.width, covered.height)
        let ringDepth = max(6, min(16, Int(round(Double(minDim) * 0.25))))

        // Strictly disjoint strips outside `covered`, clipped to `selectionBounds`.
        let topStrip = IntRect(cgRect: CGRect(
            x: covered.minX,
            y: max(selectionBounds.minY, covered.minY - ringDepth),
            width: covered.width,
            height: max(0, covered.minY - max(selectionBounds.minY, covered.minY - ringDepth))
        ))
        let bottomStrip = IntRect(cgRect: CGRect(
            x: covered.minX,
            y: covered.maxY,
            width: covered.width,
            height: max(0, min(selectionBounds.maxY, covered.maxY + ringDepth) - covered.maxY)
        ))
        let leftStrip = IntRect(cgRect: CGRect(
            x: max(selectionBounds.minX, covered.minX - ringDepth),
            y: covered.minY,
            width: max(0, covered.minX - max(selectionBounds.minX, covered.minX - ringDepth)),
            height: covered.height
        ))
        let rightStrip = IntRect(cgRect: CGRect(
            x: covered.maxX,
            y: covered.minY,
            width: max(0, min(selectionBounds.maxX, covered.maxX + ringDepth) - covered.maxX),
            height: covered.height
        ))

        var globalCount = 0
        var globalSum = RGB.zero
        var globalLumSum = 0.0
        var globalLumSqSum = 0.0

        func extractEdge(strip: IntRect?, horizontal: Bool) -> EdgeProfile {
            guard let strip,
                  let pixels = decodeRGBA(sourceImage: sourceImage, cropRect: strip, colorSpace: colorSpace) else {
                return .empty
            }

            let span = horizontal ? strip.width : strip.height
            let binCount = min(64, max(1, span))
            var binSums = [RGB](repeating: .zero, count: binCount)
            var binCounts = [Int](repeating: 0, count: binCount)

            let paletteTarget = 64
            let totalPixels = strip.width * strip.height
            let paletteStride = max(1, totalPixels / paletteTarget)
            var palette: [RGB] = []
            palette.reserveCapacity(min(paletteTarget, totalPixels))

            var pixelIndex = 0
            for ly in 0..<strip.height {
                let gy = strip.minY + ly
                let rowOffset = ly * strip.width * 4
                for lx in 0..<strip.width {
                    let gx = strip.minX + lx
                    defer { pixelIndex += 1 }

                    // Belt-and-suspenders exclusion: skip any pixel inside ANY mosaic box.
                    var isExcluded = false
                    for ex in excluded {
                        if ex.contains(x: gx, y: gy) {
                            isExcluded = true
                            break
                        }
                    }
                    if isExcluded { continue }

                    let off = rowOffset + lx * 4
                    let alpha = pixels[off + 3]
                    if alpha == 0 { continue }

                    // Unpremultiply if needed; opaque screenshots have alpha == 255.
                    let invA = alpha == 255 ? (1.0 / 255.0) : (1.0 / Double(alpha))
                    let c = RGB(
                        r: min(1.0, Double(pixels[off]) * invA),
                        g: min(1.0, Double(pixels[off + 1]) * invA),
                        b: min(1.0, Double(pixels[off + 2]) * invA)
                    )

                    let tangentCoord = horizontal ? lx : ly
                    let binIdx = min(binCount - 1, (tangentCoord * binCount) / span)
                    binSums[binIdx] = binSums[binIdx] + c
                    binCounts[binIdx] += 1

                    if pixelIndex % paletteStride == 0 && palette.count < paletteTarget {
                        palette.append(c)
                    }

                    globalCount += 1
                    globalSum = globalSum + c
                    let lum = c.luminance
                    globalLumSum += lum
                    globalLumSqSum += lum * lum
                }
            }

            var rawBins = [RGB](repeating: .zero, count: binCount)
            var valid = [Bool](repeating: false, count: binCount)
            var anyValid = false
            for i in 0..<binCount where binCounts[i] > 0 {
                rawBins[i] = binSums[i] * (1.0 / Double(binCounts[i]))
                valid[i] = true
                anyValid = true
            }
            guard anyValid else { return .empty }

            // Ensure palette is non-empty whenever valid bins exist.
            if palette.isEmpty {
                for i in 0..<binCount where valid[i] {
                    palette.append(rawBins[i])
                }
            }

            // Gentle 1D smoothing across valid neighbors avoids harsh 1px edge streaks
            // when adjacent visible text sits close to the box perimeter.
            var smoothed = rawBins
            let smoothRadius = min(2, binCount / 4)
            if smoothRadius > 0 {
                for i in 0..<binCount where valid[i] {
                    var acc = RGB.zero
                    var wSum = 0.0
                    let lo = max(0, i - smoothRadius)
                    let hi = min(binCount - 1, i + smoothRadius)
                    for j in lo...hi where valid[j] {
                        let dist = abs(j - i)
                        let w = Double(smoothRadius + 1 - dist)
                        acc = acc + rawBins[j] * w
                        wSum += w
                    }
                    if wSum > 0 {
                        smoothed[i] = acc * (1.0 / wSum)
                    }
                }
            }

            return EdgeProfile(bins: smoothed, valid: valid, palette: palette, hasData: true)
        }

        let top = extractEdge(strip: topStrip, horizontal: true)
        let bottom = extractEdge(strip: bottomStrip, horizontal: true)
        let left = extractEdge(strip: leftStrip, horizontal: false)
        let right = extractEdge(strip: rightStrip, horizontal: false)

        if globalCount == 0 {
            return ExteriorModel(
                top: .empty,
                bottom: .empty,
                left: .empty,
                right: .empty,
                meanColor: .neutralFallback,
                stdDev: 0,
                hasAnyExterior: false
            )
        }

        let invCount = 1.0 / Double(globalCount)
        let meanColor = globalSum * invCount
        let meanLum = globalLumSum * invCount
        let variance = max(0.0, globalLumSqSum * invCount - meanLum * meanLum)
        return ExteriorModel(
            top: top,
            bottom: bottom,
            left: left,
            right: right,
            meanColor: meanColor,
            stdDev: sqrt(variance),
            hasAnyExterior: true
        )
    }

    // MARK: - Privacy Mosaic Synthesis

    private static func renderMosaic(
        covered: IntRect,
        exterior: ExteriorModel,
        strength: CGFloat,
        imageScale: CGFloat,
        seed: UInt64,
        colorSpace: CGColorSpace
    ) -> CGImage? {
        // Consistent visual tile size across 1x and Retina displays.
        // At default strength 20 on 2x Retina: ~11pt = 22px tiles.
        // Even at strength 1: zero interior pixels are ever read.
        let tilePoints = max(4.0, strength * 0.55)
        let blockPx = max(4, Int((tilePoints * imageScale).rounded()))
        let cols = max(1, Int(ceil(Double(covered.width) / Double(blockPx))))
        let rows = max(1, Int(ceil(Double(covered.height) / Double(blockPx))))

        let rowBytes = cols * 4
        var buffer = [UInt8](repeating: 255, count: rowBytes * rows)

        // Adaptive contrast: on uniform backgrounds (e.g. white chat bubble, dark
        // terminal, WeChat green), give crisp mosaic tile variation; on high-variance
        // photos/splits, let surrounding palette colors lead with gentler extra jitter.
        let contrastSpan = 0.16 * (1.0 - min(0.65, exterior.stdDev * 2.4))
        let paletteMix = exterior.stdDev > 0.01 ? 0.32 : 0.0

        for ty in 0..<rows {
            let v = (Double(ty) + 0.5) / Double(rows)
            let rowOffset = ty * rowBytes
            for tx in 0..<cols {
                let u = (Double(tx) + 0.5) / Double(cols)

                let base = exterior.baseColor(u: u, v: v)
                let blendedBase: RGB
                if paletteMix > 0 {
                    let edgeRoll = unitFloat(seed: seed, x: tx, y: ty, salt: 1)
                    let idxRoll = unitFloat(seed: seed, x: tx, y: ty, salt: 2)
                    let sample = exterior.nearbyPaletteSample(
                        u: u,
                        v: v,
                        edgeRoll: edgeRoll,
                        indexRoll: idxRoll
                    )
                    blendedBase = RGB.mix(base, sample, t: paletteMix)
                } else {
                    blendedBase = base
                }

                // Triangular-ish distribution for natural tile variety without harsh outliers.
                let r1 = unitFloat(seed: seed, x: tx, y: ty, salt: 3)
                let r2 = unitFloat(seed: seed, x: tx, y: ty, salt: 4)
                let signedNoise = (r1 + r2) - 1.0  // in [-1, 1]

                let cr = (unitFloat(seed: seed, x: tx, y: ty, salt: 5) - 0.5) * 0.022
                let cg = (unitFloat(seed: seed, x: tx, y: ty, salt: 6) - 0.5) * 0.022
                let cb = (unitFloat(seed: seed, x: tx, y: ty, salt: 7) - 0.5) * 0.022

                let tileColor = applyTonalShift(
                    to: blendedBase,
                    signedNoise: signedNoise,
                    contrast: contrastSpan,
                    chromaNoise: (cr, cg, cb)
                )

                let off = rowOffset + tx * 4
                buffer[off]     = toByte(tileColor.r)
                buffer[off + 1] = toByte(tileColor.g)
                buffer[off + 2] = toByte(tileColor.b)
                buffer[off + 3] = 255
            }
        }

        return makeOpaqueCGImage(
            rgba: buffer,
            width: cols,
            height: rows,
            colorSpace: colorSpace,
            shouldInterpolate: false
        )
    }

    // MARK: - Privacy Frosted Blur Synthesis

    private static func renderBlur(
        covered: IntRect,
        exterior: ExteriorModel,
        strength: CGFloat,
        imageScale: CGFloat,
        seed: UInt64,
        colorSpace: CGColorSpace
    ) -> CGImage? {
        // Synthesize at a bounded working resolution for instant 60fps dragging
        // even across 5K displays; Gaussian blur has no energy above this Nyquist.
        let maxWorkDim = 256
        let maxSide = max(covered.width, covered.height)
        let downScale = maxSide > maxWorkDim ? Double(maxWorkDim) / Double(maxSide) : 1.0
        let workW = max(1, Int(round(Double(covered.width) * downScale)))
        let workH = max(1, Int(round(Double(covered.height) * downScale)))

        let rowBytes = workW * 4
        var source = [UInt8](repeating: 255, count: rowBytes * workH)

        // Three edge-extended box passes approximate a Gaussian kernel cleanly via vImage.
        let blurRadius = max(1.0, strength * 0.65 * imageScale * CGFloat(downScale))

        // Scale pre-blur cloud wavelengths above the Gaussian filter cutoff so organic
        // tonal blotches survive heavy blur radii instead of averaging back to flat.
        let boxPointsW = Double(covered.width) / Double(imageScale)
        let boxPointsH = Double(covered.height) / Double(imageScale)
        let effectiveSigmaPts = max(3.0, Double(strength) * 0.55)
        let wavelengthX = max(24.0, effectiveSigmaPts * 3.2)
        let wavelengthY = max(16.0, effectiveSigmaPts * 2.2)
        let freqX = max(1.4, boxPointsW / wavelengthX)
        let freqY = max(1.1, boxPointsH / wavelengthY)

        // On uniform backgrounds (e.g. white chat bubble), give an unmistakable soft
        // frosted-glass smudge; on high-contrast scenes/splits, preserve crisp tonal
        // transitions from the surrounding boundary with subtle organic frosting.
        let lowVarianceWeight = 1.0 - min(0.88, exterior.stdDev * 2.8)
        let preBlurContrast = 0.24 * lowVarianceWeight

        for y in 0..<workH {
            let v = (Double(y) + 0.5) / Double(workH)
            // Smoothly taper synthetic cloud contrast right at the perimeter toward
            // the exterior border color (while remaining 100% opaque — never alpha-blending
            // with hidden interior pixels!).
            let edgeV = min(v, 1.0 - v)
            let rowOffset = y * rowBytes

            for x in 0..<workW {
                let u = (Double(x) + 0.5) / Double(workW)
                let edgeU = min(u, 1.0 - u)
                let edgeFactor = smoothstep(0.0, 0.14, min(edgeU, edgeV))

                let base = exterior.baseColor(u: u, v: v)

                let n1 = smoothValueNoise2D(seed: seed, x: u * freqX, y: v * freqY, salt: 11)
                let n2 = smoothValueNoise2D(seed: seed, x: u * freqX * 2.1 + 7.3, y: v * freqY * 2.1 - 3.1, salt: 23)
                let combinedNoise = min(max((n1 * 0.68 + n2 * 0.32), -1.0), 1.0)

                // Keep a soft uniform frosted lift inside uniform boxes so the redacted
                // region reads clearly as blurred even at mid-noise crossings.
                let frostedColor = applyTonalShift(
                    to: base,
                    signedNoise: combinedNoise,
                    contrast: preBlurContrast * (0.25 + 0.75 * edgeFactor)
                )

                let off = rowOffset + x * 4
                source[off]     = toByte(frostedColor.r)
                source[off + 1] = toByte(frostedColor.g)
                source[off + 2] = toByte(frostedColor.b)
                source[off + 3] = 255
            }
        }

        guard var blurred = boxGaussianBlurRGBA(
            source,
            width: workW,
            height: workH,
            radius: blurRadius
        ) else {
            return makeOpaqueCGImage(
                rgba: source,
                width: workW,
                height: workH,
                colorSpace: colorSpace,
                shouldInterpolate: true
            )
        }

        // Apply a delicate post-blur frosted-glass modulation (purely from `seed`) on
        // low-variance colored/neutral surfaces so the redacted area remains clearly
        // distinguishable as frosted blur even on mid-tone backgrounds like green bubbles.
        let frostSheenContrast = 0.11 * lowVarianceWeight
        if frostSheenContrast > 0.015 {
            let sheenFreqX = max(2.2, boxPointsW / 20.0)
            let sheenFreqY = max(1.4, boxPointsH / 14.0)
            for y in 0..<workH {
                let v = (Double(y) + 0.5) / Double(workH)
                let edgeV = min(v, 1.0 - v)
                let rowOffset = y * rowBytes
                for x in 0..<workW {
                    let u = (Double(x) + 0.5) / Double(workW)
                    let edgeU = min(u, 1.0 - u)
                    let edgeFactor = smoothstep(0.0, 0.18, min(edgeU, edgeV))
                    let localContrast = frostSheenContrast * edgeFactor
                    if localContrast <= 0.001 { continue }

                    let off = rowOffset + x * 4
                    let cur = RGB(
                        r: Double(blurred[off]) / 255.0,
                        g: Double(blurred[off + 1]) / 255.0,
                        b: Double(blurred[off + 2]) / 255.0
                    )
                    // Soft organic smudge + gentle frosted tint so mid-tone boxes read clearly.
                    let w1 = smoothValueNoise2D(seed: seed, x: u * sheenFreqX + 19.1, y: v * sheenFreqY - 5.7, salt: 37)
                    let w2 = smoothValueNoise2D(seed: seed, x: u * sheenFreqX * 2.3 - 11.4, y: v * sheenFreqY * 2.3 + 8.2, salt: 53)
                    let wave = min(max(w1 * 0.72 + w2 * 0.28, -1.0), 1.0)
                    // Slight inward contrast bias mimics blurred ink density over uniform backgrounds.
                    let lum = cur.luminance
                    let inkBias = lum > 0.45 ? -0.35 : 0.35
                    let shifted = applyTonalShift(
                        to: cur,
                        signedNoise: min(max(wave * 0.85 + inkBias, -1.0), 1.0),
                        contrast: localContrast
                    )
                    blurred[off]     = toByte(shifted.r)
                    blurred[off + 1] = toByte(shifted.g)
                    blurred[off + 2] = toByte(shifted.b)
                    blurred[off + 3] = 255
                }
            }
        }

        return makeOpaqueCGImage(
            rgba: blurred,
            width: workW,
            height: workH,
            colorSpace: colorSpace,
            shouldInterpolate: true
        )
    }

    // MARK: - vImage Gaussian Blur Helper

    private static func boxGaussianBlurRGBA(
        _ sourceInput: [UInt8],
        width: Int,
        height: Int,
        radius: CGFloat
    ) -> [UInt8]? {
        let rowBytes = width * 4
        let byteCount = rowBytes * height
        guard width > 0, height > 0, sourceInput.count == byteCount else { return nil }

        var source = sourceInput
        var passOne = [UInt8](repeating: 255, count: byteCount)
        var passTwo = [UInt8](repeating: 255, count: byteCount)
        var output = [UInt8](repeating: 255, count: byteCount)

        let maxKernelRadius = max(1, min(64, max(width, height)))
        let kernelRadius = min(maxKernelRadius, max(1, Int(radius.rounded())))
        let kernelSize = UInt32(kernelRadius * 2 + 1)
        let flags = vImage_Flags(kvImageEdgeExtend)
        var error = kvImageNoError

        source.withUnsafeMutableBytes { sourceBytes in
            passOne.withUnsafeMutableBytes { firstBytes in
                passTwo.withUnsafeMutableBytes { secondBytes in
                    output.withUnsafeMutableBytes { outputBytes in
                        var sourceBuffer = vImage_Buffer(
                            data: sourceBytes.baseAddress!,
                            height: vImagePixelCount(height),
                            width: vImagePixelCount(width),
                            rowBytes: rowBytes
                        )
                        var firstBuffer = vImage_Buffer(
                            data: firstBytes.baseAddress!,
                            height: vImagePixelCount(height),
                            width: vImagePixelCount(width),
                            rowBytes: rowBytes
                        )
                        var secondBuffer = vImage_Buffer(
                            data: secondBytes.baseAddress!,
                            height: vImagePixelCount(height),
                            width: vImagePixelCount(width),
                            rowBytes: rowBytes
                        )
                        var outputBuffer = vImage_Buffer(
                            data: outputBytes.baseAddress!,
                            height: vImagePixelCount(height),
                            width: vImagePixelCount(width),
                            rowBytes: rowBytes
                        )

                        error = vImageBoxConvolve_ARGB8888(
                            &sourceBuffer, &firstBuffer, nil, 0, 0,
                            kernelSize, kernelSize, nil, flags
                        )
                        guard error == kvImageNoError else { return }
                        error = vImageBoxConvolve_ARGB8888(
                            &firstBuffer, &secondBuffer, nil, 0, 0,
                            kernelSize, kernelSize, nil, flags
                        )
                        guard error == kvImageNoError else { return }
                        error = vImageBoxConvolve_ARGB8888(
                            &secondBuffer, &outputBuffer, nil, 0, 0,
                            kernelSize, kernelSize, nil, flags
                        )
                    }
                }
            }
        }

        guard error == kvImageNoError else { return nil }
        return output
    }

    // MARK: - Color, Noise & Image Utilities

    private static func applyTonalShift(
        to color: RGB,
        signedNoise t: Double,
        contrast: Double,
        chromaNoise: (Double, Double, Double) = (0, 0, 0)
    ) -> RGB {
        guard contrast > 0.0001 else { return color }
        let lum = color.luminance
        let maxC = max(color.r, max(color.g, color.b))
        let minC = min(color.r, min(color.g, color.b))
        let saturation = maxC > 0.001 ? (maxC - minC) / maxC : 0.0

        // Bias center inward away from pure white/black clipping so uniform white
        // pages produce crisp light-gray tiles/clouds instead of half-clipped flat white.
        let halfSpan = contrast * 0.5
        let safeCenter = min(max(lum, halfSpan * 1.08), 1.0 - halfSpan * 1.08)
        let targetLum = min(max(safeCenter + t * halfSpan, 0.015), 0.985)
        let deltaLum = targetLum - lum

        let outR: Double
        let outG: Double
        let outB: Double

        if saturation > 0.08 && lum > 0.05 && lum < 0.95 {
            let scale = min(max(targetLum / max(lum, 0.05), 0.78), 1.22)
            outR = color.r * scale * 0.65 + (color.r + deltaLum) * 0.35 + chromaNoise.0
            outG = color.g * scale * 0.65 + (color.g + deltaLum) * 0.35 + chromaNoise.1
            outB = color.b * scale * 0.65 + (color.b + deltaLum) * 0.35 + chromaNoise.2
        } else {
            outR = color.r + deltaLum
            outG = color.g + deltaLum
            outB = color.b + deltaLum
        }

        return RGB(
            r: min(max(outR, 0), 1),
            g: min(max(outG, 0), 1),
            b: min(max(outB, 0), 1)
        )
    }

    @inline(__always)
    private static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        let t = min(max((x - edge0) / max(edge1 - edge0, 1e-6), 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    private static func smoothValueNoise2D(
        seed: UInt64,
        x: Double,
        y: Double,
        salt: UInt64
    ) -> Double {
        let x0 = Int(floor(x))
        let y0 = Int(floor(y))
        let fx = x - Double(x0)
        let fy = y - Double(y0)
        let sx = fx * fx * fx * (fx * (fx * 6.0 - 15.0) + 10.0)
        let sy = fy * fy * fy * (fy * (fy * 6.0 - 15.0) + 10.0)

        let n00 = unitFloat(seed: seed, x: x0, y: y0, salt: salt) * 2.0 - 1.0
        let n10 = unitFloat(seed: seed, x: x0 + 1, y: y0, salt: salt) * 2.0 - 1.0
        let n01 = unitFloat(seed: seed, x: x0, y: y0 + 1, salt: salt) * 2.0 - 1.0
        let n11 = unitFloat(seed: seed, x: x0 + 1, y: y0 + 1, salt: salt) * 2.0 - 1.0

        let nx0 = n00 + (n10 - n00) * sx
        let nx1 = n01 + (n11 - n01) * sx
        return nx0 + (nx1 - nx0) * sy
    }

    @inline(__always)
    private static func hash64(_ value: UInt64) -> UInt64 {
        var z = value &+ 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    @inline(__always)
    private static func unitFloat(seed: UInt64, x: Int, y: Int, salt: UInt64) -> Double {
        let mixed = seed
            ^ (UInt64(bitPattern: Int64(x)) &* 0xD1B54A32D192ED03)
            ^ (UInt64(bitPattern: Int64(y)) &* 0x94D049BB133111EB)
            ^ (salt &* 0x9E3779B97F4A7C15)
        let h = hash64(mixed)
        return Double(h >> 11) * (1.0 / Double(1 << 53))
    }

    @inline(__always)
    private static func toByte(_ value: Double) -> UInt8 {
        UInt8(min(255, max(0, Int((value * 255.0).rounded()))))
    }

    private static func workingColorSpace(for image: CGImage) -> CGColorSpace {
        let fallback = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let cs = image.colorSpace, cs.model == .rgb else { return fallback }
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
            .union(.byteOrder32Big)
        // Verify CoreGraphics accepts this RGB color space for 8-bit RGBA contexts.
        var probe: UInt32 = 0
        let supported = withUnsafeMutableBytes(of: &probe) { bytes in
            CGContext(
                data: bytes.baseAddress,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: cs,
                bitmapInfo: bitmapInfo.rawValue
            ) != nil
        }
        return supported ? cs : fallback
    }

    private static func decodeRGBA(
        sourceImage: CGImage,
        cropRect: IntRect,
        colorSpace: CGColorSpace
    ) -> [UInt8]? {
        guard let cropped = sourceImage.cropping(to: cropRect.cgRect) else { return nil }
        let width = cropped.width
        let height = cropped.height
        guard width > 0, height > 0 else { return nil }

        let rowBytes = width * 4
        var buffer = [UInt8](repeating: 0, count: rowBytes * height)
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
            .union(.byteOrder32Big)
        let drew = buffer.withUnsafeMutableBytes { bytes -> Bool in
            guard let ctx = CGContext(
                data: bytes.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: rowBytes,
                space: colorSpace,
                bitmapInfo: bitmapInfo.rawValue
            ) else { return false }
            ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drew ? buffer : nil
    }

    private static func makeOpaqueCGImage(
        rgba: [UInt8],
        width: Int,
        height: Int,
        colorSpace: CGColorSpace,
        shouldInterpolate: Bool
    ) -> CGImage? {
        let rowBytes = width * 4
        guard width > 0, height > 0, rgba.count == rowBytes * height,
              let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }

        // Tag as noneSkipLast (fully opaque) so CoreGraphics overwrites underlying
        // hidden pixels without alpha blending.
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)
            .union(.byteOrder32Big)
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: rowBytes,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: shouldInterpolate,
            intent: .defaultIntent
        )
    }
}

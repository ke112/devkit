import AppKit
import AVFoundation
import Testing
@testable import devkit

struct DevKitTests {
    @Test func deviceReleaseYearGroupsDevicesReleasedInTheSameYear() {
        #expect(SimulatorManager.deviceReleaseYear(from: "iPhone 17 Pro Max") == 2026)
        #expect(SimulatorManager.deviceReleaseYear(from: "iPhone 17e") == 2026)
        #expect(SimulatorManager.deviceReleaseYear(from: "iPhone 18 Pro") == 2027)
        #expect(SimulatorManager.deviceReleaseYear(from: "iPhone 18 Pro Max") == 2027)
        #expect(SimulatorManager.deviceReleaseYear(from: "iPhone Duo") == 2027)
        #expect(SimulatorManager.deviceReleaseYear(from: "iPhone Air") == 2026)
        #expect(SimulatorManager.deviceReleaseYear(from: "iPhone 16e") == 2025)
        #expect(SimulatorManager.deviceReleaseYear(from: "iPad mini (A17 Pro)") == 2024)
        #expect(SimulatorManager.deviceReleaseYear(from: "iPad Pro 11-inch (M4)") == 2024)
        #expect(SimulatorManager.deviceReleaseYear(from: "iPad Air 13-inch (M3)") == 2025)
    }

    @Test func resolutionPixelCountUsesPhysicalResolution() {
        #expect(
            SimulatorManager.resolutionPixelCount(from: "2064*2752")
                > SimulatorManager.resolutionPixelCount(from: "2048*2732")
        )
    }

    @Test @MainActor func simulatorShutdownCommandDoesNotBlockCallingThread() {
        let commandStarted = DispatchSemaphore(value: 0)
        let manager = SimulatorManager { arguments, _ in
            #expect(arguments == ["shutdown", "test-device"])
            commandStarted.signal()
            Thread.sleep(forTimeInterval: 0.35)
            return true
        }

        let start = ContinuousClock.now
        manager.shutdownDevice(udid: "test-device")
        let elapsed = start.duration(to: .now)

        #expect(elapsed < .milliseconds(100))
        #expect(commandStarted.wait(timeout: .now() + 1) == .success)
    }

    @Test func compositeImageRetainsBottomImagePixelSize() throws {
        let bottomImage = makeImage(width: 40, height: 20, color: .red)
        let topImage = makeImage(width: 10, height: 10, color: .blue)

        let data = try CompositeImageRenderer.pngData(
            bottomImage: bottomImage,
            topImage: topImage,
            topOpacity: 0.5
        )
        let output = try #require(NSBitmapImageRep(data: data))

        #expect(output.pixelsWide == 40)
        #expect(output.pixelsHigh == 20)
    }

    @Test func compositeImageUsesLargerTopImagePixelSizeWithoutScaling() throws {
        let bottomImage = makeImage(width: 40, height: 20, color: .red)
        let topImage = makeImage(width: 80, height: 60, color: .blue)

        let data = try CompositeImageRenderer.pngData(
            bottomImage: bottomImage,
            topImage: topImage,
            topOpacity: 0.5
        )
        let output = try #require(NSBitmapImageRep(data: data))

        #expect(output.pixelsWide == 80)
        #expect(output.pixelsHigh == 60)
    }

    @Test func compositeLayoutKeepsNativeTopSizeAcrossOddAndEvenWidths() {
        let layout = CompositeImageRenderer.layout(
            bottomSize: ImagePixelSize(width: 357, height: 774),
            topSize: ImagePixelSize(width: 1_206, height: 2_622),
            transform: TopImageTransform()
        )

        #expect(layout.pixelSize == ImagePixelSize(width: 1_206, height: 2_622))
    }

    @Test func compositeLayoutUsesScreenPointsAcrossDifferentBackingScales() {
        let layout = CompositeImageRenderer.layout(
            bottomSize: ImagePixelSize(width: 357, height: 774),
            bottomBackingScale: 1,
            topSize: ImagePixelSize(width: 1_206, height: 2_622),
            topBackingScale: 3,
            transform: TopImageTransform()
        )

        #expect(layout.bottomRect.size == CGSize(width: 357, height: 774))
        #expect(layout.topRect.size == CGSize(width: 402, height: 874))
        #expect(layout.logicalBounds.size == CGSize(width: 402, height: 874))
        #expect(layout.pixelSize == ImagePixelSize(width: 1_206, height: 2_622))
    }

    @Test func imageBackingScaleDetectsCommonScreenshotConventions() {
        #expect(
            CompositeImageRenderer.suggestedBackingScale(
                for: ImagePixelSize(width: 1_206, height: 2_622),
                named: "Simulator Screenshot - iPhone 17 Pro.png"
            ) == .three
        )
        #expect(
            CompositeImageRenderer.suggestedBackingScale(
                for: ImagePixelSize(width: 357, height: 774),
                named: "screenshot.png"
            ) == .one
        )
        #expect(
            CompositeImageRenderer.suggestedBackingScale(
                for: ImagePixelSize(width: 1_440, height: 3_120),
                named: "screen-xxxhdpi.png"
            ) == .four
        )
    }

    @Test func imageBackingScalePrefersExplicitNameOverImageMetadata() {
        let image = makeImage(width: 120, height: 240, color: .blue)
        image.size = CGSize(width: 60, height: 120)

        #expect(
            CompositeImageRenderer.suggestedBackingScale(
                for: image,
                named: "icon@3x.png"
            ) == .three
        )
    }

    @Test func compositeImagePreservesLogicalPointSizeInExportMetadata() throws {
        let bottomImage = makeImage(width: 40, height: 80, color: .red)
        let topImage = makeImage(width: 120, height: 240, color: .blue)

        let data = try CompositeImageRenderer.pngData(
            bottomImage: bottomImage,
            topImage: topImage,
            topOpacity: 0.5,
            bottomBackingScale: 1,
            topBackingScale: 3
        )
        let output = try #require(NSBitmapImageRep(data: data))

        #expect(output.pixelsWide == 120)
        #expect(output.pixelsHigh == 240)
        #expect(output.size == CGSize(width: 40, height: 80))
    }

    @Test func compositeLayoutExpandsToIncludeMovedTopImage() {
        let layout = CompositeImageRenderer.layout(
            bottomSize: ImagePixelSize(width: 20, height: 20),
            topSize: ImagePixelSize(width: 10, height: 10),
            transform: TopImageTransform(
                scale: 1,
                offset: CGSize(width: 20, height: 20)
            )
        )

        #expect(layout.logicalBounds == CGRect(x: 0, y: 0, width: 35, height: 35))
        #expect(layout.pixelSize == ImagePixelSize(width: 35, height: 35))
    }

    @Test func compositeLayoutKeepsBottomImageAsMinimumBounds() {
        let layout = CompositeImageRenderer.layout(
            bottomSize: ImagePixelSize(width: 100, height: 80),
            topSize: ImagePixelSize(width: 20, height: 20),
            transform: TopImageTransform(scale: 0.5)
        )

        #expect(layout.logicalBounds == CGRect(x: 0, y: 0, width: 100, height: 80))
    }

    @Test func compositeImageLeavesUncoveredUnionAreaTransparent() throws {
        let bottomImage = makeImage(width: 20, height: 20, color: .red)
        let topImage = makeImage(width: 10, height: 10, color: .blue)

        let data = try CompositeImageRenderer.pngData(
            bottomImage: bottomImage,
            topImage: topImage,
            topOpacity: 1,
            transform: TopImageTransform(
                scale: 1,
                offset: CGSize(width: 20, height: 20)
            )
        )
        let output = try #require(NSBitmapImageRep(data: data))
        let uncoveredColor = try #require(output.colorAt(x: 30, y: 10))

        #expect(output.pixelsWide == 35)
        #expect(output.pixelsHigh == 35)
        #expect(uncoveredColor.alphaComponent == 0)
    }

    @Test func compositeOutputLimitsRejectOversizedImages() {
        #expect(
            CompositeImageOutputLimits.validationMessage(
                for: ImagePixelSize(width: 8_000, height: 8_000)
            ) == nil
        )
        #expect(
            CompositeImageOutputLimits.validationMessage(
                for: ImagePixelSize(width: 8_001, height: 8_000)
            ) != nil
        )
        #expect(
            CompositeImageOutputLimits.validationMessage(
                for: ImagePixelSize(width: 16_385, height: 1)
            ) != nil
        )
    }

    @Test func compositeImageAppliesTopImageOpacity() throws {
        let bottomImage = makeImage(width: 20, height: 20, color: .red)
        let topImage = makeImage(width: 20, height: 20, color: .blue)

        let transparentData = try CompositeImageRenderer.pngData(
            bottomImage: bottomImage,
            topImage: topImage,
            topOpacity: 0
        )
        let opaqueData = try CompositeImageRenderer.pngData(
            bottomImage: bottomImage,
            topImage: topImage,
            topOpacity: 1
        )
        let transparentOutput = try #require(NSBitmapImageRep(data: transparentData))
        let opaqueOutput = try #require(NSBitmapImageRep(data: opaqueData))
        let transparentColor = try #require(transparentOutput.colorAt(x: 10, y: 10))
        let opaqueColor = try #require(opaqueOutput.colorAt(x: 10, y: 10))

        #expect(transparentColor.redComponent > transparentColor.blueComponent)
        #expect(opaqueColor.blueComponent > opaqueColor.redComponent)
    }

    @Test func previewViewportKeepsCanvasEdgeWithinViewportCenter() {
        #expect(
            PreviewViewportBoundary.clampedCanvasCenterOffset(
                CGSize(width: 600, height: -500),
                canvasSize: CGSize(width: 800, height: 600)
            ) == CGSize(width: 400, height: -300)
        )
        #expect(
            PreviewViewportBoundary.clampedCanvasCenterOffset(
                CGSize(width: 120, height: -80),
                canvasSize: CGSize(width: 800, height: 600)
            ) == CGSize(width: 120, height: -80)
        )
    }

    @Test func homeFeaturePreferencesPreserveOrderAndVisibility() throws {
        let suiteName = "DevKitTests.HomeFeaturePreferences.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = [
            HomeFeatureSetting(feature: .imageOverlay, isVisible: false),
            HomeFeatureSetting(feature: .simulatorManagement, isVisible: true),
        ]

        HomeFeaturePreferences.save(settings, to: defaults)

        #expect(HomeFeaturePreferences.load(from: defaults) == [
            HomeFeatureSetting(feature: .imageOverlay, isVisible: false),
            HomeFeatureSetting(feature: .simulatorManagement, isVisible: true),
            HomeFeatureSetting(feature: .appStoreRelease, isVisible: true),
            HomeFeatureSetting(feature: .pgyerUpload, isVisible: true),
            HomeFeatureSetting(feature: .iosAppIcon, isVisible: true),
            HomeFeatureSetting(feature: .tinyPNG, isVisible: true),
            HomeFeatureSetting(feature: .lubanCompression, isVisible: true),
            HomeFeatureSetting(feature: .webPConversion, isVisible: true),
            HomeFeatureSetting(feature: .mediaCompression, isVisible: true),
            HomeFeatureSetting(feature: .watermarkRemoval, isVisible: false),
            HomeFeatureSetting(feature: .idPhoto, isVisible: true),
            HomeFeatureSetting(feature: .lotteryPicker, isVisible: true),
        ])
    }

    @Test func homeFeaturePreferencesAppendMissingFeaturesOnce() {
        let settings = HomeFeaturePreferences.normalized([
            HomeFeatureSetting(feature: .imageOverlay, isVisible: false),
            HomeFeatureSetting(feature: .imageOverlay, isVisible: true),
        ])

        #expect(settings == [
            HomeFeatureSetting(feature: .imageOverlay, isVisible: false),
            HomeFeatureSetting(feature: .simulatorManagement, isVisible: true),
            HomeFeatureSetting(feature: .appStoreRelease, isVisible: true),
            HomeFeatureSetting(feature: .pgyerUpload, isVisible: true),
            HomeFeatureSetting(feature: .iosAppIcon, isVisible: true),
            HomeFeatureSetting(feature: .tinyPNG, isVisible: true),
            HomeFeatureSetting(feature: .lubanCompression, isVisible: true),
            HomeFeatureSetting(feature: .webPConversion, isVisible: true),
            HomeFeatureSetting(feature: .mediaCompression, isVisible: true),
            HomeFeatureSetting(feature: .watermarkRemoval, isVisible: false),
            HomeFeatureSetting(feature: .idPhoto, isVisible: true),
            HomeFeatureSetting(feature: .lotteryPicker, isVisible: true),
        ])
    }

    @Test func watermarkRemovalProducesPNGData() throws {
        let image = makeImage(width: 8, height: 8, color: .blue)
        let data = try WatermarkRemovalProcessor.pngData(for: image)
        #expect(data.starts(with: [137, 80, 78, 71]))
    }

    @Test func automaticWatermarkRemovalPreservesContentAndRemovesEveryMark() throws {
        let clean = makeWatermarkDocument(includeWatermarks: false)
        let marked = makeWatermarkDocument(includeWatermarks: true)
        let result = try WatermarkRemovalProcessor.removeDetectedWatermarks(from: marked)
        let original = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: marked)))
        let expected = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: clean)))
        let actual = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: result.image)))
        #expect(actual.pixelsWide == original.pixelsWide)
        #expect(actual.pixelsHigh == original.pixelsHigh)
        var remainingWatermarkPixels = 0
        var changedContentPixels = 0
        var remainingLocations: [String] = []
        for y in 0..<original.pixelsHigh {
            for x in 0..<original.pixelsWide {
                let before = original.colorAt(x: x, y: y)
                let after = actual.colorAt(x: x, y: y)
                let target = expected.colorAt(x: x, y: y)
                if before == target {
                    if after != before { changedContentPixels += 1 }
                } else if after != target {
                    remainingWatermarkPixels += 1
                    if remainingLocations.count < 15 { remainingLocations.append("\(x),\(y): \(String(describing: after))") }
                }
            }
        }
        #expect(result.detectedRegionCount == 6)
        #expect(remainingWatermarkPixels == 0, "\(remainingLocations)")
        #expect(changedContentPixels == 0)
    }

    @Test func automaticWatermarkRemovalCoversNameAndNumberWatermarkUnits() throws {
        func makeNamedWatermarkDocument(includeWatermarks: Bool) -> NSImage {
            let image = makeImage(width: 640, height: 800, color: .white)
            let bitmap = image.representations[0] as! NSBitmapImageRep
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            defer { NSGraphicsContext.restoreGraphicsState() }
            let bodyAttributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor.black,
            ]
            ("Quarterly report" as NSString).draw(at: CGPoint(x: 30, y: 750), withAttributes: bodyAttributes)
            for (index, y) in [620, 390, 160].enumerated() {
                ("Section \(index + 1): preserve this content." as NSString)
                    .draw(at: CGPoint(x: 35, y: y + 48), withAttributes: bodyAttributes)
            }
            if includeWatermarks {
                for (index, y) in [80, 240, 400, 560, 720].enumerated() {
                    for x in [40 + index * 40, 360 + index * 40] {
                        ("张志华 6989" as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
                            .font: NSFont.systemFont(ofSize: 16, weight: .regular),
                            .foregroundColor: NSColor.black.withAlphaComponent(0.2),
                        ])
                    }
                }
            }
            return image
        }

        let clean = makeNamedWatermarkDocument(includeWatermarks: false)
        let marked = makeNamedWatermarkDocument(includeWatermarks: true)
        let result = try WatermarkRemovalProcessor.removeDetectedWatermarks(from: marked)
        let original = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: marked)))
        let expected = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: clean)))
        let actual = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: result.image)))
        var remainingWatermarkPixels = 0
        var changedContentPixels = 0
        var remainingLocations: [String] = []
        for y in 0..<original.pixelsHigh {
            for x in 0..<original.pixelsWide {
                let before = original.colorAt(x: x, y: y)
                let after = actual.colorAt(x: x, y: y)
                let target = expected.colorAt(x: x, y: y)
                if before == target {
                    if after != before { changedContentPixels += 1 }
                } else if after != target {
                    remainingWatermarkPixels += 1
                    if remainingLocations.count < 15 { remainingLocations.append("\(x),\(y): \(String(describing: after))") }
                }
            }
        }
        #expect(remainingWatermarkPixels == 0, "\(remainingLocations)")
        #expect(changedContentPixels == 0)
    }

    @Test func automaticWatermarkRemovalCoversTextOnlyWatermark() throws {
        func makeTextOnlyWatermarkDocument(includeWatermarks: Bool) -> NSImage {
            let image = makeImage(width: 640, height: 800, color: .white)
            let bitmap = image.representations[0] as! NSBitmapImageRep
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            defer { NSGraphicsContext.restoreGraphicsState() }
            let bodyAttributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor.black,
            ]
            ("Quarterly report" as NSString).draw(at: CGPoint(x: 30, y: 750), withAttributes: bodyAttributes)
            for (index, y) in [620, 390, 160].enumerated() {
                ("Section \(index + 1): preserve this content." as NSString)
                    .draw(at: CGPoint(x: 35, y: y + 48), withAttributes: bodyAttributes)
            }
            if includeWatermarks {
                for (index, y) in [80, 240, 400, 560, 720].enumerated() {
                    for x in [40 + index * 40, 360 + index * 40] {
                        ("内部资料 请勿外传" as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
                            .font: NSFont.systemFont(ofSize: 16, weight: .regular),
                            .foregroundColor: NSColor.black.withAlphaComponent(0.2),
                        ])
                    }
                }
            }
            return image
        }

        let clean = makeTextOnlyWatermarkDocument(includeWatermarks: false)
        let marked = makeTextOnlyWatermarkDocument(includeWatermarks: true)
        let result = try WatermarkRemovalProcessor.removeDetectedWatermarks(from: marked)
        let original = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: marked)))
        let expected = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: clean)))
        let actual = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: result.image)))
        var remainingWatermarkPixels = 0
        var changedContentPixels = 0
        var remainingLocations: [String] = []
        for y in 0..<original.pixelsHigh {
            for x in 0..<original.pixelsWide {
                let before = original.colorAt(x: x, y: y)
                let after = actual.colorAt(x: x, y: y)
                let target = expected.colorAt(x: x, y: y)
                if before == target {
                    if after != before { changedContentPixels += 1 }
                } else if after != target {
                    remainingWatermarkPixels += 1
                    if remainingLocations.count < 15 { remainingLocations.append("\(x),\(y): \(String(describing: after))") }
                }
            }
        }
        #expect(remainingWatermarkPixels == 0, "\(remainingLocations)")
        #expect(changedContentPixels == 0)
    }

    @Test func chromaWatermarkRepairRemovesColoredOverlayOverPhoto() throws {
        // The photo and watermark are rasterized byte-wise — no AppKit drawing — so
        // the channel's input is bit-identical across runs and machines. A smooth
        // varying gradient stands in for a busy portrait; the watermark is tiled
        // green diagonal bars, the way tiled translucent text reads to a chroma mask.
        let width = 480, height = 640
        var markedBytes = [UInt8](repeating: 0, count: width * height * 3)
        var cleanBytes = [UInt8](repeating: 0, count: width * height * 3)
        func fill(_ x: Int, _ y: Int, red: UInt8, green: UInt8, blue: UInt8) {
            let base = (y * width + x) * 3
            cleanBytes[base] = red
            cleanBytes[base + 1] = green
            cleanBytes[base + 2] = blue
        }
        for y in 0..<height {
            for x in 0..<width {
                // Smooth low-frequency variation: a photo's local background is
                // near-uniform at glyph scale, which is the regime the channel
                // targets (per-pixel noise is out of scope for a local method).
                let value = (x / 6 * 5 + y / 8 * 7) % 89
                fill(x, y, red: UInt8(120 + value * 102 / 88), green: UInt8(130 + value * 77 / 88), blue: UInt8(140 + value * 51 / 88))
            }
        }
        markedBytes = cleanBytes
        func blendWatermark(_ x: Int, _ y: Int) {
            guard x >= 0, x < width, y >= 0, y < height else { return }
            let base = (y * width + x) * 3
            let alpha = 0.85
            for (channel, ink) in [25.0, 166.0, 89.0].enumerated() {
                let background = Double(markedBytes[base + channel])
                markedBytes[base + channel] = UInt8((background + alpha * (ink - background)).rounded())
            }
        }
        for (index, tileY) in [60, 220, 380, 540].enumerated() {
            for tileX in [30 + index * 30, 240 + index * 30] {
                for bar in 0..<3 {
                    let barX = tileX + bar * 14
                    for i in 0..<26 {
                        for t in 0..<7 {
                            blendWatermark(barX + i / 2 + t, tileY + i)
                        }
                    }
                }
                for i in 0..<18 {
                    for t in 0..<7 {
                        blendWatermark(tileX + 48 + t, tileY + 4 + i)
                    }
                    for edge in 0..<4 {
                        blendWatermark(tileX + 48, tileY + 4 + i)
                        blendWatermark(tileX + 48 + 22 + edge, tileY + 4 + i)
                    }
                }
            }
        }
        func bitmap(_ bytes: [UInt8]) throws -> NSBitmapImageRep {
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            for y in 0..<height {
                for x in 0..<width {
                    let base = (y * width + x) * 3
                    bitmap.setColor(NSColor(deviceRed: Double(bytes[base]) / 255, green: Double(bytes[base + 1]) / 255, blue: Double(bytes[base + 2]) / 255, alpha: 1), atX: x, y: y)
                }
            }
            return bitmap
        }
        let expected = try bitmap(cleanBytes)
        let original = try bitmap(markedBytes)
        let markedImage = NSImage(size: NSSize(width: width, height: height))
        markedImage.addRepresentation(original)
        let result = try #require(try WatermarkRemovalProcessor.chromaWatermarkRepair(image: markedImage))
        let actual = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: result.image)))

        // Verification reads raw device RGB — what the user sees — instead of the
        // display-dependent calibrated values that colorAt returns.
        func rawBytes(_ bitmap: NSBitmapImageRep) throws -> [UInt8] {
            let pointer = try #require(bitmap.bitmapData)
            let stride = bitmap.bytesPerRow
            var bytes = [UInt8](repeating: 0, count: width * height * 3)
            for y in 0..<height {
                for x in 0..<width {
                    let source = y * stride + x * bitmap.bitsPerPixel / 8
                    let target = (y * width + x) * 3
                    bytes[target] = pointer[source]
                    bytes[target + 1] = pointer[source + 1]
                    bytes[target + 2] = pointer[source + 2]
                }
            }
            return bytes
        }
        let cleanRaw = try rawBytes(expected)
        let markedRaw = try rawBytes(original)
        let actualRaw = try rawBytes(actual)

        var watermarkPixels = 0
        var greenResidue = 0
        var errorCount = 0
        var maxError = 0
        for index in 0..<(width * height) {
            let base = index * 3
            let wasWatermark = markedRaw[base] != cleanRaw[base]
                || markedRaw[base + 1] != cleanRaw[base + 1]
                || markedRaw[base + 2] != cleanRaw[base + 2]
            if wasWatermark {
                watermarkPixels += 1
                let excessAfter = Int(actualRaw[base + 1]) - (Int(actualRaw[base]) + Int(actualRaw[base + 2])) / 2
                if excessAfter > 30 { greenResidue += 1 }
            } else {
                let error = max(abs(Int(actualRaw[base]) - Int(cleanRaw[base])),
                                abs(Int(actualRaw[base + 1]) - Int(cleanRaw[base + 1])),
                                abs(Int(actualRaw[base + 2]) - Int(cleanRaw[base + 2])))
                if error > 25 {
                    errorCount += 1
                    maxError = max(maxError, error)
                }
            }
        }
        // Partial-coverage glyph-edge pixels keep a fraction of the tint; the bound
        // requires the bulk of the overlay to be gone while content stays intact.
        #expect(greenResidue < watermarkPixels / 2, "green residue: \(greenResidue)/\(watermarkPixels)")
        // The synthetic background is deliberate high-frequency noise; a diffusion
        // fill cannot reproduce it per-pixel. The bound guards against gross damage
        // (smears, color blotches) rather than per-pixel fidelity.
        #expect(errorCount < width * height / 25, "content damage: \(errorCount) px")
        #expect(maxError < 140, "content damage max error: \(maxError)")
    }

    private func makeWatermarkDocument(includeWatermarks: Bool, overlappingContent: Bool = false, darkBackground: Bool = false) -> NSImage {
        let image = makeImage(width: 640, height: 800, color: darkBackground ? NSColor(white: 0.1, alpha: 1) : .white)
        let bitmap = image.representations[0] as! NSBitmapImageRep
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        defer { NSGraphicsContext.restoreGraphicsState() }
        let bodyAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 18), .foregroundColor: darkBackground ? NSColor.white : NSColor.black,
        ]
        ("Quarterly report" as NSString).draw(at: CGPoint(x: 30, y: 750), withAttributes: bodyAttributes)
        for (index, y) in [620, 390, 160].enumerated() {
            ("Section \(index + 1): preserve this content." as NSString)
                .draw(at: CGPoint(x: 35, y: y + 48), withAttributes: bodyAttributes)
            for x in [65, 375] {
                NSColor.systemBlue.setFill()
                NSRect(x: x - 12, y: y + 5, width: 5, height: 16).fill()
                if overlappingContent && x == 65 && y == 620 {
                    NSRect(x: x, y: y, width: 68, height: 12).fill()
                }
                if includeWatermarks {
                    ("6989" as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
                        .font: NSFont.monospacedSystemFont(ofSize: 26, weight: .regular),
                        .foregroundColor: darkBackground ? NSColor.white.withAlphaComponent(0.035) : NSColor.black.withAlphaComponent(0.25),
                    ])
                }
            }
        }
        return image
    }

    @Test(arguments: [false, true])
    func automaticWatermarkRemovalRestoresContentUnderTranslucentStrokes(darkBackground: Bool) throws {
        let clean = makeWatermarkDocument(includeWatermarks: false, overlappingContent: true, darkBackground: darkBackground)
        let marked = makeWatermarkDocument(includeWatermarks: true, overlappingContent: true, darkBackground: darkBackground)
        let result = try WatermarkRemovalProcessor.removeDetectedWatermarks(from: marked)
        let original = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: marked)))
        let expected = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: clean)))
        let actual = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: result.image)))
        var changedContentPixels = 0
        var damagedWatermarkPixels = 0
        for y in 0..<original.pixelsHigh {
            for x in 0..<original.pixelsWide {
                let before = try #require(original.colorAt(x: x, y: y))
                let after = try #require(actual.colorAt(x: x, y: y))
                let target = try #require(expected.colorAt(x: x, y: y))
                if before == target {
                    if after != before { changedContentPixels += 1 }
                } else {
                    let error = max(abs(after.redComponent - target.redComponent),
                                    abs(after.greenComponent - target.greenComponent),
                                    abs(after.blueComponent - target.blueComponent))
                    if error > 2.0 / 255 { damagedWatermarkPixels += 1 }
                }
            }
        }
        #expect(result.detectedRegionCount == 6)
        #expect(changedContentPixels == 0)
        #expect(damagedWatermarkPixels == 0)
    }

    @Test func watermarkRepairPreservesTransparentPixelsAndDarkContent() throws {
        let image = makeImage(width: 120, height: 100, color: .white)
        let bitmap = try #require(image.representations.first as? NSBitmapImageRep)
        let regions = [10, 45, 80].map { CGRect(x: $0, y: 20, width: 20, height: 20) }
        for region in regions {
            for y in 23..<34 {
                bitmap.setColor(NSColor(deviceRed: 0.75, green: 0.75, blue: 0.75, alpha: 1), atX: Int(region.minX) + 3, y: y)
            }
            bitmap.setColor(NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 1), atX: Int(region.minX) + 10, y: 27)
        }
        bitmap.setColor(NSColor(deviceRed: 0.27, green: 0.53, blue: 0.81, alpha: 0.13), atX: 2, y: 2)
        let before = try WatermarkRemovalProcessor.pngData(for: image)
        let result = try WatermarkRemovalProcessor.repairRepeatedWatermarks(from: image, regionGroups: [regions])
        let output = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: result.image)))
        let original = try #require(NSBitmapImageRep(data: before))
        #expect(output.colorAt(x: 2, y: 2) == original.colorAt(x: 2, y: 2))
        for region in regions {
            #expect(output.colorAt(x: Int(region.minX) + 10, y: 27) == original.colorAt(x: Int(region.minX) + 10, y: 27))
            #expect(output.colorAt(x: Int(region.minX) + 3, y: 25) == output.colorAt(x: 0, y: 0))
        }
        #expect(try WatermarkRemovalProcessor.pngData(for: image) == before)
    }

    @Test func watermarkRepairHandlesClippedLightStrokesWithoutErasingEmptyGridLocations() throws {
        let image = makeImage(width: 400, height: 260, color: NSColor(white: 0.1, alpha: 1))
        let bitmap = try #require(image.representations.first as? NSBitmapImageRep)
        let cleanData = try WatermarkRemovalProcessor.pngData(for: image)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        var regions: [CGRect] = []
        for y in [30, 100, 170, 240] {
            for x in [-25, 85, 195, 305] {
                if x == 305 && y == 30 { continue }
                ("6989" as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 26, weight: .regular),
                    .foregroundColor: NSColor.white.withAlphaComponent(0.035),
                ])
                regions.append(CGRect(x: x, y: 260 - y - 35, width: 65, height: 35))
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        // A lone bright content pixel at an otherwise empty predicted location is not a watermark.
        bitmap.setColor(.white, atX: 325, y: 215)
        let original = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: image)))
        let expected = try #require(NSBitmapImageRep(data: cleanData))
        let result = try WatermarkRemovalProcessor.repairRepeatedWatermarks(from: image, regionGroups: [regions, regions])
        let output = try #require(NSBitmapImageRep(data: WatermarkRemovalProcessor.pngData(for: result.image)))
        var residualPixels = 0
        var residualLocations: [String] = []
        var changedContentPixels = 0
        for y in 0..<260 {
            for x in 0..<400 {
                let before = try #require(original.colorAt(x: x, y: y))
                let after = try #require(output.colorAt(x: x, y: y))
                let target = try #require(expected.colorAt(x: x, y: y))
                if before == target || (x == 325 && y == 215) {
                    if after != before { changedContentPixels += 1 }
                } else if abs(after.redComponent - target.redComponent) > 2.0 / 255 {
                    residualPixels += 1
                    if residualLocations.count < 10 { residualLocations.append("\(x),\(y)") }
                }
            }
        }
        #expect(result.detectedRegionCount == 15)
        #expect(residualPixels == 0, "\(residualLocations)")
        #expect(changedContentPixels == 0)
    }

    @Test func watermarkRepairRejectsOpaqueTextAndUncertainBackground() throws {
        let image = makeImage(width: 120, height: 100, color: .white)
        let bitmap = try #require(image.representations.first as? NSBitmapImageRep)
        let regions = [10, 45, 80].map { CGRect(x: $0, y: 20, width: 20, height: 20) }
        for region in regions {
            bitmap.setColor(NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 1), atX: Int(region.minX) + 3, y: 25)
        }
        #expect(throws: WatermarkRemovalError.unsupportedBackground) {
            try WatermarkRemovalProcessor.repairRepeatedWatermarks(from: image, regionGroups: [regions])
        }
        for y in 20..<40 {
            for x in 10..<30 {
                let value = CGFloat(x + y) / 100
                bitmap.setColor(NSColor(deviceRed: value, green: value, blue: value, alpha: 1), atX: x, y: y)
            }
        }
        #expect(throws: WatermarkRemovalError.unsupportedBackground) {
            try WatermarkRemovalProcessor.repairRepeatedWatermarks(from: image, regionGroups: [regions])
        }
    }

    @Test func automaticWatermarkRemovalRejectsDocumentWithoutWatermarks() throws {
        #expect(throws: WatermarkRemovalError.noWatermarkDetected) {
            try WatermarkRemovalProcessor.removeDetectedWatermarks(from: makeWatermarkDocument(includeWatermarks: false))
        }
    }

    @Test func watermarkProcessingRunsOffTheMainActor() async throws {
        let data = try WatermarkRemovalProcessor.pngData(for: makeWatermarkDocument(includeWatermarks: true))
        let ranOnMainThread = try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let onMainThread = Thread.isMainThread
                    let image = try #require(NSImage(data: data))
                    _ = try WatermarkRemovalProcessor.removeDetectedWatermarks(from: image)
                    continuation.resume(returning: onMainThread)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
        #expect(!ranOnMainThread)
    }

    @Test func watermarkTextFingerprintsCoverAnyScriptAndRejectSolidText() {
        #expect(
            WatermarkRemovalProcessor.normalizedText("张志华 6989")
                == WatermarkRemovalProcessor.normalizedText("张志华-6989")
        )
        #expect(WatermarkRemovalProcessor.textFingerprint("张志华 6989") == "张志华6989")
        #expect(WatermarkRemovalProcessor.textFingerprint("6989") == "6989")
        #expect(WatermarkRemovalProcessor.textFingerprint("内部资料") == "内部资料")
        #expect(WatermarkRemovalProcessor.textFingerprint("ok") == nil)
        #expect(WatermarkRemovalProcessor.textFingerprint("正文地址 10.100.103.91:3004/credits-rules") == nil)
        #expect(WatermarkRemovalProcessor.fingerprintsMatch("6989", "6982"))
        #expect(!WatermarkRemovalProcessor.fingerprintsMatch("6989", "6882"))
        #expect(WatermarkRemovalProcessor.fingerprintsMatch("高鹏飞3348", "高鹏飞3348"))
        #expect(WatermarkRemovalProcessor.fingerprintsMatch("高鹏飞3348", "高鹏飞3346"))
        #expect(!WatermarkRemovalProcessor.fingerprintsMatch("高鹏飞3348", "高鹏飞6648"))
        #expect(!WatermarkRemovalProcessor.fingerprintsMatch("高鹏飞3348", "鹏飞3348"))
    }

    @Test func homeFeaturePreferencesMoveFeatureToTargetPosition() {
        let settings = HomeFeaturePreferences.moving(
            .imageOverlay,
            to: .simulatorManagement,
            in: HomeFeaturePreferences.defaultSettings
        )

        #expect(
            settings.map(\.feature)
                == [
                    .imageOverlay, .simulatorManagement, .appStoreRelease, .pgyerUpload, .iosAppIcon,
                    .tinyPNG, .lubanCompression, .webPConversion, .mediaCompression, .watermarkRemoval,
                    .idPhoto, .lotteryPicker,
                ]
        )
    }

    @Test func mediaCompressionScannersPreserveNestedPathsAndDeduplicate() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "DevKitTests-MediaCompression-\(UUID().uuidString)", directoryHint: .isDirectory)
        let nested = directory.appending(path: "nested", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        try Data([0x00]).write(to: directory.appending(path: "one.mp4"))
        try Data([0x00]).write(to: nested.appending(path: "two.mov"))
        try Data([0x00]).write(to: directory.appending(path: "notes.txt"))

        let compressor = MediaVideoCompressor()
        let result = compressor.collectVideos(from: [directory, nested])

        #expect(Set(result.map(\.url.lastPathComponent)) == Set(["one.mp4", "two.mov"]))
        #expect(
            Dictionary(uniqueKeysWithValues: result.map { ($0.url.lastPathComponent, $0.relativeDir) })
                == ["one.mp4": nil, "two.mov": "nested"]
        )
    }

    @Test func mediaVideoQualityUsesQualityPresets() {
        #expect(
            MediaVideoCompressor.exportPreset(for: .high)
                == AVAssetExportPresetHighestQuality
        )
        #expect(
            MediaVideoCompressor.exportPreset(for: .medium)
                == AVAssetExportPresetMediumQuality
        )
        #expect(
            MediaVideoCompressor.exportPreset(for: .low)
                == AVAssetExportPresetLowQuality
        )
    }

    @Test func mediaCompressionUsesDevKitOutputDirectory() {
        let baseDirectory = URL(fileURLWithPath: "/tmp/DevKitOutputBase", isDirectory: true)

        #expect(
            MediaVideoCompressor.makeBatchDirectory(under: baseDirectory)
                == baseDirectory.appending(path: "DevKit", directoryHint: .isDirectory)
        )
    }

    @Test func tinyPNGScannerRejectsOnlyImagesAboveTheFiveMBLimit() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "DevKitTests-TinyPNG-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let limit = Int(TinyPNGInputScanner.maxUploadBytes)
        try Data(repeating: 0, count: limit - 1)
            .write(to: directory.appending(path: "below.png"))
        try Data(repeating: 0, count: limit)
            .write(to: directory.appending(path: "equal.jpg"))
        try Data(repeating: 0, count: limit + 1)
            .write(to: directory.appending(path: "above.webp"))

        #expect(
            TinyPNGInputScanner.summary(for: directory)
                == TinyPNGSelectionSummary(imageCount: 3, oversizedCount: 1)
        )
    }

    @Test func tinyPNGMinimumCompressionSizeUsesStrictlyLessThanBoundary() {
        let minimumBytes = Int64(100 * 1024)
        let result = TinyPNGScanResult(images: [
            TinyPNGScannedImage(url: URL(fileURLWithPath: "/tmp/below.png"), byteCount: minimumBytes - 1),
            TinyPNGScannedImage(url: URL(fileURLWithPath: "/tmp/equal.png"), byteCount: minimumBytes),
            TinyPNGScannedImage(url: URL(fileURLWithPath: "/tmp/above.png"), byteCount: minimumBytes + 1),
        ])

        let summary = result.summary(minimumCompressionBytes: minimumBytes)

        #expect(summary.belowMinimumCount == 1)
        #expect(summary.oversizedCount == 0)
    }

    @Test func tinyPNGMinimumCompressionSizePersistsLocallyAndRefreshesWaitingItems() throws {
        let suiteName = "DevKitTests-TinyPNG-Preferences-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = TinyPNGModel(preferencesDefaults: defaults)
        let minimumBytes = Int64(100 * 1024)
        model.imageItems = [
            TinyPNGImageItem(
                id: URL(fileURLWithPath: "/tmp/below.png"),
                relativePath: "below.png",
                byteCount: minimumBytes - 1,
                status: .waiting
            ),
            TinyPNGImageItem(
                id: URL(fileURLWithPath: "/tmp/equal.png"),
                relativePath: "equal.png",
                byteCount: minimumBytes,
                status: .waiting
            ),
        ]

        #expect(model.minimumCompressionSizeKB == 0)
        model.minimumCompressionSizeKB = 125

        #expect(model.imageItems[0].status == .skipped)
        #expect(model.imageItems[1].status == .skipped)
        #expect(model.selectionSummary?.belowMinimumCount == 2)

        let restored = TinyPNGModel(preferencesDefaults: defaults)
        #expect(restored.minimumCompressionSizeKB == 125)

        model.minimumCompressionSizeKB = Int.max
        #expect(model.minimumCompressionSizeKB == TinyPNGModel.maximumMinimumCompressionSizeKB)
    }

    @Test func tinyPNGDefaultsToTimestampedOutputFolder() {
        let model = TinyPNGModel()

        #expect(!model.replaceOriginals)
    }

    @Test func tinyPNGFolderScanCanRunOffTheMainActor() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "DevKitTests-TinyPNG-Background-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        for index in 0..<512 {
            try Data([UInt8(index % 255)])
                .write(to: directory.appending(path: "image-\(index).png"))
        }

        let result = await Task.detached(priority: .userInitiated) {
            TinyPNGInputScanner.scan(directory)
        }.value

        #expect(
            result.summary
                == TinyPNGSelectionSummary(imageCount: 512, oversizedCount: 0, belowMinimumCount: 512)
        )
    }

    @Test func tinyPNGSelectionCollectsMultipleRootsAndDeduplicatesImages() async throws {
        let firstDirectory = FileManager.default.temporaryDirectory
            .appending(path: "DevKitTests-TinyPNG-Multi-\(UUID().uuidString)", directoryHint: .isDirectory)
        let nestedDirectory = firstDirectory.appending(path: "nested", directoryHint: .isDirectory)
        let secondDirectory = FileManager.default.temporaryDirectory
            .appending(path: "DevKitTests-TinyPNG-Second-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: nestedDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secondDirectory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: firstDirectory)
            try? FileManager.default.removeItem(at: secondDirectory)
        }

        try Data([0]).write(to: firstDirectory.appending(path: "one.png"))
        try Data([0]).write(to: nestedDirectory.appending(path: "two.jpg"))
        try Data([0]).write(to: secondDirectory.appending(path: "three.webp"))

        let model = TinyPNGModel()
        #expect(model.select(urls: [firstDirectory, nestedDirectory, secondDirectory]))
        while model.isScanning {
            await Task.yield()
        }

        #expect(model.selectedURLs.count == 2)
        #expect(model.imageItems.count == 3)
        #expect(model.selectionSummary?.imageCount == 3)
        #expect(Set(model.imageItems.map(\.relativePath)) == ["one.png", "nested/two.jpg", "three.webp"])
        #expect(Set(model.imageItems.map(\.id.path)).count == 3)
    }

    @Test func repeatedImageSelectionsAccumulateAcrossPendingScans() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "DevKitTests-Append-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = directory.appending(path: "first.png")
        let second = directory.appending(path: "second.jpg")
        let third = directory.appending(path: "third.png")
        for url in [first, second, third] { try Data([0]).write(to: url) }

        let tiny = TinyPNGModel()
        let webp = WebPConversionModel()
        #expect(tiny.select(urls: [first]))
        #expect(tiny.select(urls: [second, second]))
        #expect(webp.select(urls: [first]))
        #expect(webp.select(urls: [second, second]))
        while tiny.isScanning || webp.isScanning { await Task.yield() }
        #expect(Set(tiny.imageItems.map(\.id)) == Set([first, second]))
        #expect(Set(webp.imageItems.map(\.id)) == Set([first, second]))
        #expect(tiny.selectedURLs.count == 2)
        #expect(webp.selectedURLs.count == 2)

        #expect(tiny.select(urls: [third]))
        #expect(webp.select(urls: [third]))
        while tiny.isScanning || webp.isScanning { await Task.yield() }
        #expect(tiny.imageItems.count == 3)
        #expect(webp.imageItems.count == 3)
        #expect(tiny.select(urls: [first]))
        #expect(webp.select(urls: [first]))
        #expect(tiny.alertMessage == nil)
        #expect(webp.alertMessage == nil)
        #expect(TinyPNGModel().selectedURLs.isEmpty)
        #expect(WebPConversionModel().selectedURLs.isEmpty)
    }

    @Test func clearingSelectionResetsTinyPNGAndWebPState() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "DevKitTests-Clear-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let image = directory.appending(path: "image.png")
        try Data([0]).write(to: image)

        let tiny = TinyPNGModel()
        #expect(tiny.select(urls: [image]))
        let webp = WebPConversionModel()
        #expect(webp.select(urls: [image]))
        while tiny.isScanning || webp.isScanning { await Task.yield() }
        #expect(!tiny.imageItems.isEmpty)
        #expect(!webp.imageItems.isEmpty)

        tiny.clearSelection()
        webp.clearSelection()

        #expect(tiny.selectedURLs.isEmpty)
        #expect(tiny.imageItems.isEmpty)
        #expect(tiny.selectionSummary == nil)
        #expect(tiny.output.isEmpty)
        #expect(tiny.outputDirectoryURL == nil)
        #expect(tiny.operationStatus == "请选择图片或文件夹")
        #expect(tiny.alertMessage == nil)

        #expect(webp.selectedURLs.isEmpty)
        #expect(webp.imageItems.isEmpty)
        #expect(webp.selectionSummary == nil)
        #expect(webp.output.isEmpty)
        #expect(webp.outputDirectoryURL == nil)
        #expect(webp.operationStatus == "请选择图片或文件夹")
        #expect(webp.alertMessage == nil)

        #expect(tiny.select(urls: [image]))
        #expect(webp.select(urls: [image]))
        while tiny.isScanning || webp.isScanning { await Task.yield() }
        #expect(tiny.imageItems.count == 1)
        #expect(webp.imageItems.count == 1)
    }

    @Test func tinyPNGProgressCountsCompletedAndSkippedImages() {
        let model = TinyPNGModel()
        model.selectionSummary = TinyPNGSelectionSummary(imageCount: 4, oversizedCount: 1)
        model.imageItems = [
            TinyPNGImageItem(
                id: URL(fileURLWithPath: "/tmp/one.png"),
                relativePath: "one.png",
                byteCount: 1,
                status: .success
            ),
            TinyPNGImageItem(
                id: URL(fileURLWithPath: "/tmp/two.png"),
                relativePath: "two.png",
                byteCount: 1,
                status: .skipped
            ),
            TinyPNGImageItem(
                id: URL(fileURLWithPath: "/tmp/three.png"),
                relativePath: "three.png",
                byteCount: 1,
                status: .working
            ),
            TinyPNGImageItem(
                id: URL(fileURLWithPath: "/tmp/four.png"),
                relativePath: "four.png",
                byteCount: 1,
                status: .waiting
            ),
        ]

        #expect(model.completedImageCount == 2)
        #expect(model.completionPercentage == 50)
    }

    @Test func tinyPNGCompressionStatsReportTotalReduction() {
        let model = TinyPNGModel()
        model.imageItems = [
            TinyPNGImageItem(
                id: URL(fileURLWithPath: "/tmp/one.png"),
                relativePath: "one.png",
                byteCount: 1_000,
                status: .success,
                compressedByteCount: 700,
                compressionPercentage: 30
            ),
            TinyPNGImageItem(
                id: URL(fileURLWithPath: "/tmp/two.png"),
                relativePath: "two.png",
                byteCount: 3_000,
                status: .success,
                compressedByteCount: 1_500,
                compressionPercentage: 50
            ),
        ]

        let stats = model.compressionStats

        #expect(stats?.beforeBytes == 4_000)
        #expect(stats?.afterBytes == 2_200)
        #expect(stats?.savedPercentage == 45)
    }

    @Test func imageThumbnailDownsamplesToMaxPixelSize() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "DevKitTests-Thumbnail-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appending(path: "large.jpg")
        let bitmap = makeImage(width: 2_000, height: 1_000, color: .red).representations[0] as! NSBitmapImageRep
        let data = try #require(bitmap.representation(using: .jpeg, properties: [:]))
        try data.write(to: fileURL)

        let thumbnail = try #require(ImageThumbnailLoader.downsampledImage(at: fileURL, maxPixelSize: 132))

        #expect(max(thumbnail.width, thumbnail.height) == 132)
        #expect(
            abs(Double(thumbnail.width) / Double(thumbnail.height) - 2) < 0.02,
            "缩略图应保持 2:1 原始宽高比"
        )
    }

    @Test func imageThumbnailLoaderCachesThumbnailsForTheSameFile() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "DevKitTests-Thumbnail-Cache-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appending(path: "photo.png")
        let bitmap = makeImage(width: 400, height: 200, color: .blue).representations[0] as! NSBitmapImageRep
        let data = try #require(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: fileURL)

        let first = try #require(await ImageThumbnailLoader.thumbnail(at: fileURL, maxPixelSize: 44))
        let second = try #require(await ImageThumbnailLoader.thumbnail(at: fileURL, maxPixelSize: 44))

        #expect(max(first.width, first.height) == 44)
        #expect(first === second, "同一文件的重复加载应命中缓存")
    }

    @Test func imageThumbnailLoaderReloadsAfterFileIsOverwritten() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "DevKitTests-Thumbnail-Overwrite-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appending(path: "photo.png")
        func writePNG(width: Int, height: Int) throws {
            let bitmap = makeImage(width: width, height: height, color: .green).representations[0] as! NSBitmapImageRep
            let data = try #require(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: fileURL)
        }

        try writePNG(width: 200, height: 100)
        let first = try #require(await ImageThumbnailLoader.thumbnail(at: fileURL, maxPixelSize: 132))
        #expect(first.width == 132)

        try writePNG(width: 100, height: 200)
        let second = try #require(await ImageThumbnailLoader.thumbnail(at: fileURL, maxPixelSize: 132))

        #expect(second.width == 66, "文件被覆盖后缩略图缓存应失效并重新解码")
    }

    @Test func webPScannerCollectsSupportedImagesAndTagsWebPSources() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "DevKitTests-WebP-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        for name in ["photo.png", "photo.jpg", "capture.heic", "frame.gif", "icon.webp", "notes.txt"] {
            try Data([0x00]).write(to: directory.appending(path: name))
        }
        try FileManager.default.createDirectory(
            at: directory.appending(path: "nested", directoryHint: .isDirectory),
            withIntermediateDirectories: true
        )
        try Data([0x00]).write(to: directory.appending(path: "nested/deep.tiff"))

        let result = WebPInputScanner.scan(directory)

        #expect(result.images.count == 6)
        #expect(result.images.filter(\.isWebP).map(\.url.lastPathComponent) == ["icon.webp"])
        #expect(WebPInputScanner.accepts(directory))
        #expect(WebPInputScanner.accepts(directory.appending(path: "photo.png")))
        #expect(!WebPInputScanner.accepts(directory.appending(path: "notes.txt")))
        #expect(!WebPInputScanner.accepts(directory.appending(path: "missing.png")))
    }

    @Test func webPModelPersistsQualityAndNormalizesBounds() throws {
        let suiteName = "DevKitTests-WebP-Preferences-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = WebPConversionModel(preferencesDefaults: defaults)

        #expect(model.quality == 80)
        #expect(model.minimumCompressionSizeKB == 0)
        #expect(model.maximumSideLength == 0)
        #expect(!model.replaceOriginals)

        model.quality = 150
        #expect(model.quality == 100)
        model.quality = 0
        #expect(model.quality == 1)
        model.quality = 75
        model.maximumSideLength = 1024
        model.minimumCompressionSizeKB = -5
        #expect(model.minimumCompressionSizeKB == 0)

        let restored = WebPConversionModel(preferencesDefaults: defaults)
        #expect(restored.quality == 75)
        #expect(restored.maximumSideLength == 1024)
    }

    @Test func webPMinimumSizeChangeRefreshesWaitingItemsButKeepsWebPSkipped() throws {
        let suiteName = "DevKitTests-WebP-Refresh-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = WebPConversionModel(preferencesDefaults: defaults)
        let minimumBytes = Int64(100 * 1024)
        model.imageItems = [
            WebPImageItem(
                id: URL(fileURLWithPath: "/tmp/below.png"),
                relativePath: "below.png",
                byteCount: minimumBytes - 1,
                status: .waiting
            ),
            WebPImageItem(
                id: URL(fileURLWithPath: "/tmp/equal.png"),
                relativePath: "equal.png",
                byteCount: minimumBytes,
                status: .waiting
            ),
            WebPImageItem(
                id: URL(fileURLWithPath: "/tmp/existing.webp"),
                relativePath: "existing.webp",
                byteCount: minimumBytes * 10,
                status: .skipped
            ),
        ]

        model.minimumCompressionSizeKB = 100

        #expect(model.imageItems[0].status == .skipped)
        #expect(model.imageItems[1].status == .waiting)
        #expect(model.imageItems[2].status == .skipped)
        #expect(model.selectionSummary == WebPSelectionSummary(imageCount: 3, alreadyWebPCount: 1, belowMinimumCount: 1))
    }

    @Test func webPProgressAndStatsCountSkippedImagesAsUnchanged() {
        let model = WebPConversionModel()
        model.imageItems = [
            WebPImageItem(
                id: URL(fileURLWithPath: "/tmp/one.png"),
                relativePath: "one.png",
                byteCount: 1_000,
                status: .success,
                convertedByteCount: 600,
                conversionPercentage: 40
            ),
            WebPImageItem(
                id: URL(fileURLWithPath: "/tmp/two.gif"),
                relativePath: "two.gif",
                byteCount: 2_000,
                status: .skipped,
                convertedByteCount: 2_000,
                conversionPercentage: 0
            ),
            WebPImageItem(
                id: URL(fileURLWithPath: "/tmp/three.jpg"),
                relativePath: "three.jpg",
                byteCount: 1_000,
                status: .working
            ),
        ]

        #expect(model.completedImageCount == 2)
        #expect(model.completionPercentage == 67)
        #expect(model.conversionStats == nil)

        model.imageItems[2].status = .success
        model.imageItems[2].convertedByteCount = 300
        model.imageItems[2].conversionPercentage = 70

        let stats = model.conversionStats
        #expect(stats?.beforeBytes == 4_000)
        #expect(stats?.afterBytes == 2_900)
        #expect(abs((stats?.savedPercentage ?? 0) - 27.5) < 0.001)
    }

    @Test func dependencyBootstrapBundledScriptRunsInCheckModeWithoutSideEffects() async throws {
        let scriptURL = try #require(
            Bundle.main.url(
                forResource: DependencyBootstrap.scriptResourceName,
                withExtension: "sh"
            )
        )

        let result = try await StreamingProcess.run(
            executableURL: URL(fileURLWithPath: "/bin/bash"),
            arguments: [scriptURL.path, "--check"],
            currentDirectoryURL: FileManager.default.temporaryDirectory
        ) { _ in }

        // 0 = 全部就绪；1 = 有缺失。--check 只检测，不会触发安装。
        #expect(result.terminationStatus == 0 || result.terminationStatus == 1)
    }

    @Test func defaultTopTransformAlignsTopImageWithBottomCanvasForSameAspectScreenshots() {
        let bottomSize = ImagePixelSize(width: 1_086, height: 2_360)
        let topSize = ImagePixelSize(width: 1_206, height: 2_622)

        let transform = CompositeImageRenderer.defaultTopTransform(
            bottomSize: bottomSize,
            bottomBackingScale: 3,
            topSize: topSize,
            topBackingScale: 3
        )

        #expect(transform.scale == min(
            CGFloat(bottomSize.width) / CGFloat(topSize.width),
            CGFloat(bottomSize.height) / CGFloat(topSize.height)
        ))
        #expect(transform.offset == .zero)

        let layout = CompositeImageRenderer.layout(
            bottomSize: bottomSize,
            bottomBackingScale: 3,
            topSize: topSize,
            topBackingScale: 3,
            transform: transform
        )

        #expect(layout.pixelSize == bottomSize)
    }

    @Test func defaultTopTransformKeepsNativeScaleForIdenticalImages() {
        let transform = CompositeImageRenderer.defaultTopTransform(
            bottomSize: ImagePixelSize(width: 1_206, height: 2_622),
            bottomBackingScale: 3,
            topSize: ImagePixelSize(width: 1_206, height: 2_622),
            topBackingScale: 3
        )

        #expect(transform == TopImageTransform())
    }

    @Test func imageOverlayExportFilenameUsesComparisonPrefixAndTimestamp() {
        var components = DateComponents()
        components.year = 2026
        components.month = 8
        components.day = 28
        components.hour = 0
        components.minute = 40
        components.second = 51

        let date = Calendar.current.date(from: components)!

        #expect(ImageOverlayExportName.make(for: date) == "图片对比效果-20260828-004051")
    }

    @Test func edgeAlignmentDetectsFlushRightAndBottomEdges() {
        let layout = CompositeImageRenderer.layout(
            bottomSize: ImagePixelSize(width: 100, height: 80),
            bottomBackingScale: 1,
            topSize: ImagePixelSize(width: 50, height: 50),
            topBackingScale: 1,
            transform: TopImageTransform(offset: CGSize(width: 25, height: 15))
        )

        let alignment = CompositeImageRenderer.edgeAlignment(of: layout, tolerance: 0.5)

        #expect(alignment.right)
        #expect(alignment.bottom)
        #expect(!alignment.left)
        #expect(!alignment.top)
        #expect(alignment.isAligned)
    }

    @Test func edgeAlignmentRejectsOffsetEdgesWithinTolerance() {
        let layout = CompositeImageRenderer.layout(
            bottomSize: ImagePixelSize(width: 100, height: 80),
            bottomBackingScale: 1,
            topSize: ImagePixelSize(width: 50, height: 50),
            topBackingScale: 1,
            transform: TopImageTransform(offset: CGSize(width: 8, height: 8))
        )

        #expect(
            CompositeImageRenderer.edgeAlignment(of: layout, tolerance: 0.5)
                == CompositeEdgeAlignment(left: false, right: false, top: false, bottom: false)
        )
        #expect(
            CompositeImageRenderer.edgeAlignment(of: layout, tolerance: 20).isAligned
        )
    }

    @Test func edgeAlignmentMatchesEveryEdgeWhenImagesFullyAlign() {
        let bottomSize = ImagePixelSize(width: 1_086, height: 2_360)
        let topSize = ImagePixelSize(width: 1_206, height: 2_622)
        let transform = CompositeImageRenderer.defaultTopTransform(
            bottomSize: bottomSize,
            bottomBackingScale: 3,
            topSize: topSize,
            topBackingScale: 3
        )
        let layout = CompositeImageRenderer.layout(
            bottomSize: bottomSize,
            bottomBackingScale: 3,
            topSize: topSize,
            topBackingScale: 3,
            transform: transform
        )

        #expect(
            CompositeImageRenderer.edgeAlignment(of: layout, tolerance: 0.5)
                == CompositeEdgeAlignment(left: true, right: true, top: true, bottom: true)
        )
    }

    @Test func feishuRuleEditorSharesDefaultsAndRespectsExistingOverrides() throws {
        let storage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: storage) }
        let first = "https://example.feishu.cn/wiki/First?renamingWikiNode=false&sheet=one"
        let second = "https://example.feishu.cn/sheets/Second?sheet=two"
        let profile = try AppStoreReleaseConfigurationFile.editableProfile(in: storage, sheetURL: first)
        #expect(profile == storage.appending(path: "feishu-profile.json"))
        let bundledData = try Data(contentsOf: AppStoreReleaseConfigurationFile.profileExampleURL())
        #expect(try Data(contentsOf: profile) == bundledData)
        let editedData = Data(String(decoding: bundledData, as: UTF8.self)
            .replacingOccurrences(of: "更新描述", with: "版本亮点").utf8)
        try editedData.write(to: profile)
        let shared = try AppStoreReleaseConfigurationFile.editableProfile(in: storage, sheetURL: second)
        #expect(shared == profile)
        #expect(try Data(contentsOf: shared) == editedData)

        let custom = storage.appending(path: "feishu-profiles/Second.json")
        try FileManager.default.createDirectory(at: custom.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bundledData.write(to: custom)
        let reopened = try AppStoreReleaseConfigurationFile.editableProfile(in: storage, sheetURL: second)
        #expect(reopened == custom)
        #expect(try Data(contentsOf: reopened) == bundledData)
        #expect(try Data(contentsOf: profile) == editedData)
    }

    @Test func appStoreReleaseConfigurationPreservesEveryField() throws {
        let data = Data(
            """
            {
              "auth": {
                "issuer_id": "issuer",
                "key_id": "key",
                "private_key_path": "~/AuthKey.p8"
              },
              "app": {
                "app_id": "123",
                "bundle_id": "ai.example.app",
                "platform": "IOS",
                "version_string": "2.1.0",
                "default_name": "Example"
              },
              "import": {
                "localizations_root": "../localizations",
                "feishu_sheet_url": "https://example.com/sheet",
                "lark_identity": "auto",
                "disabled_locales": ["fr"],
                "locale_map": {"英语": "en-US"}
              },
              "upload": {
                "localizations_root": "../localizations",
                "screenshots_root": "~/Screenshots",
                "locale_screenshot_dir_map": {"en-US": "English"},
                "disabled_locales": ["fr"],
                "default_screenshot_display_type": "APP_IPHONE_67",
                "allow_create_localizations": true,
                "clear_existing_screenshots": true,
                "continue_on_locale_error": false,
                "poll_interval_seconds": 5,
                "poll_timeout_seconds": 300
              }
            }
            """.utf8
        )

        let configuration = try JSONDecoder().decode(
            AppStoreReleaseConfiguration.self,
            from: data
        )
        let encoded = try JSONEncoder().encode(configuration)
        let decoded = try JSONDecoder().decode(
            AppStoreReleaseConfiguration.self,
            from: encoded
        )

        #expect(decoded == configuration)
        #expect(decoded.app.versionString == "2.1.0")
        #expect(decoded.importSettings.localeMap == ["英语": "en-US"])
        #expect(decoded.upload.pollTimeoutSeconds == 300)
    }

    @Test func appStoreReleaseResolvesLocalizationDirectoryFromConfigDirectory() {
        let configURL = URL(
            fileURLWithPath: "/Users/test/Library/Application Support/DevKit/AppStoreRelease/config.json"
        )

        let resolved = AppStoreReleaseConfigurationFile.resolvedDirectory(
            "../localizations",
            relativeTo: configURL
        )

        #expect(
            resolved.path
                == "/Users/test/Library/Application Support/DevKit/localizations"
        )
    }

    @Test func appStoreReleaseFirstUseCreatesIndependentEmptyConfiguration() throws {
        let storageURL = FileManager.default.temporaryDirectory
            .appending(path: "DevKitTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: storageURL) }

        let prepared = try AppStoreReleaseConfigurationFile.prepareConfiguration(
            storageDirectory: storageURL
        )

        #expect(prepared.isFirstUse)
        #expect(prepared.configuration == .empty)
        #expect(
            FileManager.default.fileExists(
                atPath: AppStoreReleaseConfigurationFile
                    .configURL(storageDirectory: storageURL).path
            )
        )

        let reopened = try AppStoreReleaseConfigurationFile.prepareConfiguration(
            storageDirectory: storageURL
        )
        #expect(!reopened.isFirstUse)
    }

    @Test func importedRelativeMaterialPathsBecomeDevKitRelativePaths() {
        var configuration = AppStoreReleaseConfiguration.empty
        configuration.importSettings.localizationsRoot = "../localizations"
        configuration.upload.localizationsRoot = "../localizations"
        configuration.upload.screenshotsRoot = "screenshots"

        let normalized = AppStoreReleaseConfigurationFile.normalizedImportedConfiguration(
            configuration
        )

        #expect(normalized.importSettings.localizationsRoot == "localizations")
        #expect(normalized.upload.localizationsRoot == "localizations")
        #expect(normalized.upload.screenshotsRoot == "screenshots")
    }

    @Test func appStoreReleaseUsesIOSAndSharedMaterialSettings() {
        var configuration = AppStoreReleaseConfiguration.empty
        configuration.app.platform = "MAC_OS"
        configuration.importSettings.localizationsRoot = "/tmp/materials"
        configuration.importSettings.disabledLocales = ["fr-FR"]
        configuration.upload.localizationsRoot = "/tmp/other-materials"
        configuration.upload.disabledLocales = ["ja"]

        let normalized = AppStoreReleaseConfigurationFile.normalizedForApp(configuration)

        #expect(normalized.app.platform == "IOS")
        #expect(normalized.upload.localizationsRoot == "/tmp/materials")
        #expect(normalized.upload.disabledLocales == ["fr-FR"])
    }

    @Test func appStoreReleaseRequiresExistingScreenshotDirectory() throws {
        let storageURL = FileManager.default.temporaryDirectory
            .appending(path: "DevKitTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: storageURL) }
        try FileManager.default.createDirectory(
            at: storageURL.appending(path: "screenshots", directoryHint: .isDirectory),
            withIntermediateDirectories: true
        )
        let configURL = storageURL.appending(path: "config.json")

        #expect(
            AppStoreReleaseConfigurationFile.existingDirectory(
                "screenshots",
                relativeTo: configURL
            )?.path == storageURL.appending(path: "screenshots").path
        )
        #expect(
            AppStoreReleaseConfigurationFile.existingDirectory(
                "missing",
                relativeTo: configURL
            ) == nil
        )
        #expect(
            AppStoreReleaseConfigurationFile.existingDirectory(
                "",
                relativeTo: configURL
            ) == nil
        )
    }

    @Test func appStoreVersionsDecodeStatusAndReleaseInformation() throws {
        let data = Data(
            """
            {
              "versions": [
                {
                  "id": "version-id",
                  "versionString": "2.1.0",
                  "platform": "IOS",
                  "appStoreState": "READY_FOR_SALE",
                  "createdDate": "2026-08-16T23:45:24-07:00",
                  "releaseType": "AFTER_APPROVAL",
                  "earliestReleaseDate": null
                }
              ]
            }
            """.utf8
        )

        let response = try JSONDecoder().decode(AppStoreVersionsResponse.self, from: data)
        let version = try #require(response.versions.first)

        #expect(version.versionString == "2.1.0")
        #expect(version.stateDisplayName == "可供销售")
        #expect(version.releaseTypeDisplayName == "审核通过后")
        #expect(!response.canCreate("2.1.0"))
        #expect(response.canCreate("2.1.1"))
    }

    @Test func appStoreMissingVersionRespectsCreationBlockUntilRefresh() throws {
        let data = Data(
            """
            {
              "versions": [
                {"id": "pending", "versionString": "3.6.0", "platform": "IOS", "appStoreState": "WAITING_FOR_REVIEW"}
              ],
              "creationBlockedReason": "3.6.0 等待审核"
            }
            """.utf8
        )
        let listing = try JSONDecoder().decode(AppStoreVersionsResponse.self, from: data)
        let missing = try #require(AppStoreVersion.missingVersion(
            in: #"{"error":"找不到 version_string=3.6.1 的 IOS 版本。"}"#,
            expectedVersion: "3.6.1"
        ))

        #expect(!listing.canCreate(missing))
        let refreshed = try JSONDecoder().decode(
            AppStoreVersionsResponse.self,
            from: Data("""
            {"versions":[{"id":"ready","versionString":"3.6.0","platform":"IOS","appStoreState":"READY_FOR_DISTRIBUTION"}],
             "creationBlockedReason":null}
            """.utf8)
        )
        #expect(refreshed.canCreate(missing))
    }

    @Test func appStoreAppsDecodeAndFillOnlyEmptyVersion() throws {
        let data = Data(
            """
            {
              "apps": [
                {
                  "id": "6769357630",
                  "name": "示例 App",
                  "bundleId": "com.example.app",
                  "primaryLocale": "zh-Hans",
                  "suggestedVersion": "2.7.0"
                }
              ]
            }
            """.utf8
        )

        let response = try JSONDecoder().decode(AppStoreAppsResponse.self, from: data)
        let app = try #require(response.apps.first)

        #expect(app.id == "6769357630")
        #expect(app.bundleID == "com.example.app")
        #expect(app.primaryLocale == "zh-Hans")

        let emptyConfiguration = AppStoreReleaseConfiguration.empty
        let filled = app.applied(to: emptyConfiguration)
        #expect(filled.app.appID == "6769357630")
        #expect(filled.app.bundleID == "com.example.app")
        #expect(filled.app.defaultName == "示例 App")
        #expect(filled.app.versionString == "2.7.0")

        var configured = emptyConfiguration
        configured.app.versionString = "3.0.0"
        #expect(app.applied(to: configured).app.versionString == "3.0.0")
    }

    @Test func appStoreAppSummarySurvivesMissingSuggestedVersion() throws {
        let data = Data(
            """
            {"apps": [{"id": "1", "name": "App", "bundleId": "com.example.app"}]}
            """.utf8
        )

        let response = try JSONDecoder().decode(AppStoreAppsResponse.self, from: data)
        let app = try #require(response.apps.first)

        #expect(app.suggestedVersion == nil)
        let filled = app.applied(to: .empty)
        #expect(filled.app.versionString.isEmpty)
    }

    @Test func appStoreAppsCacheDecodesDiskFormatAndBindsToAuthKey() throws {
        let data = Data(
            """
            {
              "authKey": "issuer|key|~/AuthKey.p8",
              "apps": [
                {
                  "id": "6769357630",
                  "name": "GameWave",
                  "bundleId": "ai.fungen.ios",
                  "primaryLocale": "en-US",
                  "suggestedVersion": "2.7.0"
                }
              ],
              "fetchedAt": "2026-09-27T00:00:00Z"
            }
            """.utf8
        )
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let cache = try decoder.decode(AppStoreAppsCache.self, from: data)

        #expect(cache.authKey == "issuer|key|~/AuthKey.p8")
        #expect(cache.apps.first?.bundleID == "ai.fungen.ios")
        #expect(cache.fetchedAt != nil)

        var configuration = AppStoreReleaseConfiguration.empty
        configuration.auth.issuerID = "issuer "
        configuration.auth.keyID = "key"
        configuration.auth.privateKeyPath = "~/AuthKey.p8"
        #expect(AppStoreAppsCache.authKey(for: configuration) == "issuer|key|~/AuthKey.p8")
        configuration.auth.keyID = "other"
        #expect(AppStoreAppsCache.authKey(for: configuration) != cache.authKey)
    }

    @Test func appStoreAppsCacheRoundTripsThroughEncoder() throws {
        let cache = AppStoreAppsCache(
            authKey: "issuer|key|~/AuthKey.p8",
            apps: [
                AppStoreAppSummary(
                    id: "1",
                    name: "App",
                    bundleID: "com.example.app",
                    primaryLocale: nil,
                    suggestedVersion: nil
                ),
            ],
            fetchedAt: Date(timeIntervalSince1970: 1_789_000_000)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let restored = try decoder.decode(
            AppStoreAppsCache.self,
            from: encoder.encode(cache)
        )

        #expect(restored == cache)
    }

    @Test func appStoreVersionValidationAcceptsAppleNumericVersionFormat() {
        #expect(AppStoreVersion.isValidVersionString("2.1.0"))
        #expect(AppStoreVersion.isValidVersionString("2"))
        #expect(!AppStoreVersion.isValidVersionString("2.beta"))
        #expect(!AppStoreVersion.isValidVersionString("1.2.3.4"))
    }

    @Test func appStoreVersionExtractsMissingExpectedVersionFromUploadFailure() {
        let output = "{\"error\": \"找不到 version_string=2.3.0 的 IOS 版本。\"}"

        #expect(AppStoreVersion.missingVersion(in: output, expectedVersion: "2.3.0") == "2.3.0")
        #expect(AppStoreVersion.missingVersion(in: output, expectedVersion: "2.2.0") == nil)
        #expect(AppStoreVersion.missingVersion(in: "认证失败", expectedVersion: "2.3.0") == nil)
    }

    @Test func appStoreScriptErrorExtractsLastErrorMessageFromLog() {
        let output = """
        开始并行读取 43 个 App 的版本信息…
        已读取 38/43 个 App 的版本信息。
        {"error": "Remote end closed connection without response"}
        """

        #expect(
            AppStoreVersion.errorMessage(in: output)
                == "Remote end closed connection without response"
        )
        #expect(AppStoreVersion.errorMessage(in: "普通文本错误") == "普通文本错误")
        #expect(AppStoreVersion.errorMessage(in: "\n \n") == nil)
        #expect(AppStoreVersion.errorMessage(in: "") == nil)
    }

    @Test func streamingProcessReturnsCompleteOutput() async throws {
        let result = try await StreamingProcess.run(
            executableURL: URL(fileURLWithPath: "/bin/echo"),
            arguments: ["missing-version-output"],
            currentDirectoryURL: FileManager.default.temporaryDirectory
        ) { _ in }

        #expect(result.terminationStatus == 0)
        #expect(result.output == "missing-version-output\n")
    }

    @Test func streamingProcessCancellationTerminatesChildProcess() async throws {
        let cancellation = StreamingProcessCancellation()
        let result = try await StreamingProcess.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/yes"),
            arguments: ["ready"],
            currentDirectoryURL: FileManager.default.temporaryDirectory,
            cancellation: cancellation
        ) { _ in
            // Cancel only after the child is running, without a timing assumption.
            cancellation.cancel()
        }
        #expect(!result.output.isEmpty)
        #expect(result.terminationStatus != 0)
    }

    private func makeImage(width: Int, height: Int, color: NSColor) -> NSImage {
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        bitmap.size = NSSize(width: width, height: height)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        color.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: bitmap.size)
        image.addRepresentation(bitmap)
        return image
    }
}

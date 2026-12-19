import AppKit
import ImageIO

@main struct Checks {
    static var count = 0
    static func check(_ condition: @autoclosure () -> Bool, _ description: String) {
        guard condition() else { fatalError("FAIL: \(description)") }
        count += 1
        print("PASS: \(description)")
    }
    static func channelValues<T: FixedWidthInteger>(_ count: Int, _ read: (UnsafeMutablePointer<T>) -> Void) -> [UInt] {
        var values = [T](repeating: 0, count: count)
        values.withUnsafeMutableBufferPointer { read($0.baseAddress!) }
        return values.map { UInt($0) }
    }
    static func pixel(_ image: NSImage, _ x: Int, _ y: Int) -> String {
        let rep = Imaging.bitmap(image)!
        let channels = channelValues(rep.samplesPerPixel) { rep.getPixel($0, atX: x, y: y) }
        return String(format: "#%02X%02X%02X", channels[0], channels[1], channels[2])
    }
    static func pixelBytes(_ image: NSImage) -> [UInt8]? {
        guard let rep = Imaging.bitmap(image), let data = rep.bitmapData else { return nil }
        return Array(UnsafeBufferPointer(start: data, count: rep.bytesPerRow * rep.pixelsHigh))
    }
    static func samePixels(_ a: NSImage, _ b: NSImage) -> Bool {
        guard a.size == b.size, let bytes = pixelBytes(a) else { return false }
        return bytes == pixelBytes(b)
    }
    static func gradientImage(width: Int, height: Int) -> NSImage {
        Imaging.render(size: NSSize(width: width, height: height)) {
            for y in 0..<height {
                for x in 0..<width {
                    NSColor(srgbRed: CGFloat(x) / CGFloat(max(1, width - 1)), green: CGFloat(y) / CGFloat(max(1, height - 1)),
                            blue: CGFloat((x * 7 + y * 3) % 17) / 16, alpha: 1).setFill()
                    NSRect(x: x, y: y, width: 1, height: 1).fill()
                }
            }
        }
    }
    /// The PNG round trip and per-call CIContext used before the shared-context change, kept as the reference.
    static func referenceFiltered(_ image: NSImage, rect: NSRect, mosaic: Bool, strength: CGFloat) -> NSImage {
        guard let data = Imaging.png(image), let input = CIImage(data: data) else { return image }
        let amount = Double(min(80, max(2, strength)))
        let filter = input.clampedToExtent().applyingFilter(mosaic ? "CIPixellate" : "CIGaussianBlur",
            parameters: mosaic ? [kCIInputScaleKey: amount] : [kCIInputRadiusKey: amount])
        let context = CIContext(options: [.useSoftwareRenderer: true])
        guard let cg = context.createCGImage(filter, from: input.extent) else { return image }
        let filtered = NSImage(cgImage: cg, size: image.size)
        let area = rect.integral.intersection(NSRect(origin: .zero, size: image.size))
        return Imaging.render(size: image.size) {
            image.draw(at: .zero, from: .zero, operation: .copy, fraction: 1)
            filtered.draw(in: area, from: area, operation: .copy, fraction: 1)
        }
    }
    static func colorPickerChecks() {
        let solid = Imaging.render(size: NSSize(width: 40, height: 30)) {
            NSColor(srgbRed: CGFloat(0x1C) / 255, green: CGFloat(0xA7) / 255, blue: CGFloat(0xFF) / 255, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 40, height: 30).fill()
        }
        check(Imaging.hexColor(in: solid, at: NSPoint(x: 0.5, y: 0.5)) == "#1CA7FF"
                && Imaging.hexColor(in: solid, at: NSPoint(x: 20, y: 15)) == "#1CA7FF"
                && Imaging.hexColor(in: solid, at: NSPoint(x: 39.5, y: 29.5)) == "#1CA7FF",
              "solid color image samples exact uppercase #RRGGBB at several points")

        let gradient = gradientImage(width: 32, height: 24)
        let samples: [(x: Int, yFromBottom: Int)] = [(0, 0), (5, 6), (15, 12), (31, 23), (20, 4)]
        var gradientMatches = true
        for sample in samples {
            let expected = pixel(gradient, sample.x, 24 - 1 - sample.yFromBottom)
            let got = Imaging.hexColor(in: gradient, at: NSPoint(x: CGFloat(sample.x) + 0.5, y: CGFloat(sample.yFromBottom) + 0.5))
            if got != expected { gradientMatches = false }
        }
        check(gradientMatches, "multi-pixel gradient samples match distinct interior backing pixels")

        let bands = Imaging.render(size: NSSize(width: 8, height: 8)) {
            NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 8, height: 4).fill()
            NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1).setFill()
            NSRect(x: 0, y: 4, width: 8, height: 4).fill()
        }
        check(Imaging.hexColor(in: bands, at: NSPoint(x: 4, y: 7.5)) == "#0000FF"
                && Imaging.hexColor(in: bands, at: NSPoint(x: 4, y: 0.5)) == "#FF0000",
              "bottom-left image coordinates sample the top row for a point near the top")

        let retinaRep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            .retagging(with: .sRGB)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: retinaRep)
        for (x, y, color) in [(0, 0, NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)),
                              (2, 0, NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)),
                              (0, 2, NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)),
                              (2, 2, NSColor(srgbRed: 1, green: 1, blue: 0, alpha: 1))] {
            color.setFill(); NSRect(x: x, y: y, width: 2, height: 2).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        retinaRep.size = NSSize(width: 2, height: 2)
        let retina = NSImage(size: NSSize(width: 2, height: 2))
        retina.addRepresentation(retinaRep)
        let retinaBitmap = Imaging.bitmap(retina)!
        check(retinaBitmap.pixelsWide == 4 && retinaBitmap.pixelsHigh == 4 && retina.size == NSSize(width: 2, height: 2)
                && Imaging.hexColor(in: retina, at: NSPoint(x: 0.5, y: 0.5)) == "#FF0000"
                && Imaging.hexColor(in: retina, at: NSPoint(x: 1.5, y: 0.5)) == "#00FF00"
                && Imaging.hexColor(in: retina, at: NSPoint(x: 0.5, y: 1.5)) == "#0000FF"
                && Imaging.hexColor(in: retina, at: NSPoint(x: 1.5, y: 1.5)) == "#FFFF00",
              "Retina 2x backing bitmap maps image points to the expected pixels")

        let topRight = pixel(gradient, 31, 0)
        let bottomLeft = pixel(gradient, 0, 23)
        check(Imaging.hexColor(in: gradient, at: NSPoint(x: 32, y: 24)) == topRight
                && Imaging.hexColor(in: gradient, at: NSPoint(x: 1000, y: 1000)) == topRight
                && Imaging.hexColor(in: gradient, at: NSPoint(x: -5, y: -5)) == bottomLeft,
              "color sampling clamps points at the image edges and beyond")
        check(Imaging.hexColor(in: NSImage(), at: .zero) == nil, "empty image color sampling returns nil safely")

        check(ToolbarItem.allCases.firstIndex(of: .eyedropper) == ToolbarItem.allCases.firstIndex(of: .conceal)! + 1
                && ToolbarItem.allCases.firstIndex(of: .eyedropper)! + 1 == ToolbarItem.allCases.firstIndex(of: .undo)!,
              "eyedropper toolbar item sits immediately after conceal and before undo")
        check(!ToolbarItem.defaultHidden.contains("eyedropper")
                && ToolbarItem.defaultHidden.isSuperset(of: ["undo", "redo", "close"]),
              "eyedropper is visible by default while undo, redo and close stay hidden")
        let savedHidden = UserDefaults.standard.object(forKey: ToolbarItem.key)
        UserDefaults.standard.removeObject(forKey: ToolbarItem.key)
        defer {
            if let savedHidden { UserDefaults.standard.set(savedHidden, forKey: ToolbarItem.key) }
            else { UserDefaults.standard.removeObject(forKey: ToolbarItem.key) }
        }
        check(ToolbarItem.eyedropper.isVisible && !ToolbarItem.undo.isVisible && !ToolbarItem.redo.isVisible && !ToolbarItem.close.isVisible,
              "default toolbar visibility includes eyedropper and hides undo, redo and close")
        let normalized = ToolbarItem.normalizedOrder(["eyedropper", "pencil"])
        check(normalized.first == .eyedropper && normalized[1] == .pencil && normalized.count == ToolbarItem.allCases.count
                && Set(normalized).count == normalized.count,
              "normalized toolbar order preserves eyedropper and appends missing items once")
        let expectedDrawingItems: [ToolbarItem] = [.select, .pencil, .marker, .rectangle, .ellipse, .line, .arrow, .text, .number, .conceal]
        check(ToolbarItem.drawingToolItems == expectedDrawingItems
                && ToolbarItem.drawingToolItems == Array(ToolbarItem.allCases.dropFirst().prefix(10)),
              "explicit drawing-tool toolbar mapping stays correct")

        let pickCanvas = CanvasView(image: solid)
        pickCanvas.tool = .rectangle
        let annotation = AnnotationObject(tool: .rectangle, points: [NSPoint(x: 4, y: 4), NSPoint(x: 20, y: 20)],
            color: AnnotationColor(.systemRed), lineWidth: 4, strength: 14, concealStyle: .mosaic)
        pickCanvas.addAnnotation(annotation)
        pickCanvas.selectAnnotation(annotation.id)
        pickCanvas.beginColorPick()
        check(pickCanvas.isPickingColor && pickCanvas.selectedID == nil && pickCanvas.tool == .rectangle,
              "color picker starts without selection and preserves the drawing tool")
        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                      context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: KeyCode.escape)!
        check(pickCanvas.handleSelectionKey(escape) && !pickCanvas.isPickingColor && pickCanvas.tool == .rectangle,
              "Escape cancels color picking before other capture shortcuts")
        pickCanvas.beginColorPick()
        pickCanvas.tool = .pencil
        check(!pickCanvas.isPickingColor && pickCanvas.tool == .pencil, "choosing a drawing tool leaves color picking")
        pickCanvas.beginColorPick()
        pickCanvas.beginOCRSelection { _ in }
        check(!pickCanvas.isPickingColor && pickCanvas.isSelectingOCR, "starting OCR selection cancels color picking")
        pickCanvas.beginColorPick()
        check(pickCanvas.isPickingColor && !pickCanvas.isSelectingOCR, "starting color picking cancels OCR selection")
        check(pickCanvas.cancelInteraction() && !pickCanvas.isPickingColor, "cancelInteraction stops color picking")

        let captureBar = AnnotationBar(frame: NSRect(origin: .zero, size: AnnotationBar.preferredSize))
        captureBar.onCaptureSize = { _ in }
        check(captureBar.info.isHidden && !captureBar.captureSize.isHidden,
              "capture toolbar hides info and shows capture dimensions before color picking")
        let capturePickCanvas = CanvasView(image: solid)
        capturePickCanvas.beginColorPick()
        captureBar.sync(with: capturePickCanvas)
        check(!captureBar.info.isHidden && captureBar.captureSize.isHidden
                && captureBar.info.stringValue == L("색상 추출: 이미지 위를 움직여 색을 확인하고 클릭하여 #RRGGBB 복사 · Esc 취소"),
              "capture toolbar shows pick guidance while color picking and hides capture dimensions")
        var captureSizeChanges = 0
        captureBar.onSizeChange = { captureSizeChanges += 1 }
        captureBar.showPickedColor("#1CA7FF")
        check(!captureBar.info.isHidden && captureBar.captureSize.isHidden
                && captureBar.info.stringValue == L("복사됨 {0}", "#1CA7FF")
                && captureBar.info.stringValue.contains("#1CA7FF") && captureSizeChanges == 1,
              "capture toolbar shows copied color feedback and requests relayout")
        capturePickCanvas.cancelColorPick()
        captureBar.sync(with: capturePickCanvas)
        check(captureBar.info.isHidden && !captureBar.captureSize.isHidden,
              "capture toolbar restores dimensions and hides info after color picking ends")

        let pinBar = AnnotationBar(frame: NSRect(origin: .zero, size: AnnotationBar.preferredSize))
        let pinPickCanvas = CanvasView(image: solid)
        check(!pinBar.info.isHidden && pinBar.captureSize.isHidden,
              "pin/editor toolbar keeps info visible without capture dimensions")
        pinPickCanvas.beginColorPick()
        pinBar.sync(with: pinPickCanvas)
        check(!pinBar.info.isHidden && pinBar.captureSize.isHidden,
              "pin/editor toolbar keeps info visible while color picking")
        pinBar.showPickedColor("#1CA7FF")
        check(!pinBar.info.isHidden && pinBar.info.stringValue == L("복사됨 {0}", "#1CA7FF"),
              "pin/editor toolbar shows copied color feedback")
        pinPickCanvas.cancelColorPick()
        pinBar.sync(with: pinPickCanvas)
        check(!pinBar.info.isHidden && pinBar.info.stringValue == L("드래그하여 영역 선택"),
              "pin/editor toolbar clears picked message and keeps info visible after picking ends")

        let firstMouseCanvas = CanvasView(image: solid)
        let acceptsFirstMouseBeforePick = firstMouseCanvas.acceptsFirstMouse(for: nil)
        firstMouseCanvas.beginColorPick()
        check(!acceptsFirstMouseBeforePick && firstMouseCanvas.acceptsFirstMouse(for: nil),
              "canvas accepts first mouse only while color picking")
        firstMouseCanvas.cancelColorPick()
    }
    static func imagingAndRenderChecks() {
        // Image filtering must match the PNG reference pixel for pixel, including boundary inputs.
        let gradient = gradientImage(width: 64, height: 64)
        let tiny = gradientImage(width: 1, height: 1)
        for mosaic in [true, false] {
            let name = mosaic ? "mosaic" : "blur"
            let inside = NSRect(x: 10, y: 5, width: 30, height: 30)
            check(samePixels(Imaging.filtered(gradient, rect: inside, mosaic: mosaic),
                             referenceFiltered(gradient, rect: inside, mosaic: mosaic, strength: 14)),
                  "\(name) on a 64x64 gradient matches the PNG reference pixel for pixel")
            let pastEdge = NSRect(x: 50, y: 40, width: 40, height: 40)
            check(samePixels(Imaging.filtered(gradient, rect: pastEdge, mosaic: mosaic, strength: 35),
                             referenceFiltered(gradient, rect: pastEdge, mosaic: mosaic, strength: 35)),
                  "\(name) with a rect past the edge and strength 35 matches the reference")
            let outside = NSRect(x: 200, y: 200, width: 10, height: 10)
            check(samePixels(Imaging.filtered(gradient, rect: outside, mosaic: mosaic),
                             referenceFiltered(gradient, rect: outside, mosaic: mosaic, strength: 14)),
                  "\(name) with a rect outside the image matches the reference")
            let pixel = NSRect(x: 0, y: 0, width: 1, height: 1)
            check(samePixels(Imaging.filtered(tiny, rect: pixel, mosaic: mosaic),
                             referenceFiltered(tiny, rect: pixel, mosaic: mosaic, strength: 14)),
                  "\(name) on a 1x1 image matches the reference")
        }
        let empty = NSImage()
        check(Imaging.filtered(empty, rect: NSRect(x: 0, y: 0, width: 4, height: 4), mosaic: true) === empty,
              "an image without pixels falls back to returning the original image")

        // Annotation composition: an empty document renders the base, and cached prefixes match a full render.
        let base = gradientImage(width: 96, height: 64)
        check(samePixels(AnnotationDocument(base: base).rendered(), base), "empty annotation document renders the base image")
        var seed: UInt64 = 0x2545F4914F6CDD1D
        func next(_ bound: Int) -> Int {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            return Int(seed % UInt64(bound))
        }
        func randomObject() -> AnnotationObject {
            let tools: [DrawingTool] = [.rectangle, .pencil, .conceal, .ellipse, .arrow]
            let tool = tools[next(tools.count)]
            let styles: [ConcealStyle] = [.mosaic, .blur, .blackbox]
            let x = CGFloat(next(60)), y = CGFloat(next(40))
            let corner = NSPoint(x: x + CGFloat(8 + next(30)), y: y + CGFloat(6 + next(20)))
            let points = tool == .pencil
                ? [NSPoint(x: x, y: y), NSPoint(x: x + 9, y: y + 14), corner]
                : [NSPoint(x: x, y: y), corner]
            return AnnotationObject(tool: tool, points: points, color: AnnotationColor(.systemRed),
                                    lineWidth: CGFloat(2 + next(6)), strength: CGFloat(4 + next(30)), concealStyle: styles[next(styles.count)])
        }
        for trial in 0..<6 {
            let canvas = CanvasView(image: base)
            var mismatches = 0
            func compare() { if !samePixels(canvas.image, canvas.document.rendered()) { mismatches += 1 } }
            var objects: [AnnotationObject] = []
            for _ in 0..<(3 + next(4)) {
                let object = randomObject()
                objects.append(object)
                canvas.addAnnotation(object)
                compare()
            }
            // Dragging the object at index 1, then index 0, moves objects without changing the prefix below them.
            for index in [1, 0] {
                canvas.selectAnnotation(objects[index].id)
                canvas.beginDragRendering(objectAt: index)
                for _ in 0..<3 { canvas.moveSelection(dx: 3, dy: -2); compare() }
                canvas.beginDragRendering(objectAt: index)
                canvas.resizeSelection(to: NSRect(x: 4, y: 4, width: 40, height: 30)); compare()
            }
            canvas.undoEdit(); compare()
            canvas.redoEdit(); compare()
            canvas.deleteSelection(); compare()
            check(mismatches == 0, "trial \(trial): incremental composition equals a full render after every change")
        }

        // GIF encoding keeps the frame count and per-frame delays; a frame lasts until the next frame or the end.
        let archive = try! GIFArchive(maxFrames: 10, directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("promecapt-gif-check-\(UUID().uuidString)"))
        for time in [0.0, 0.1, 0.3] {
            var proposed = NSRect(origin: .zero, size: NSSize(width: 16, height: 16))
            let frame = gradientImage(width: 16, height: 16).cgImage(forProposedRect: &proposed, context: nil, hints: nil)!
            try! archive.append(frame, at: time)
        }
        let gifSource = CGImageSourceCreateWithURL(try! archive.finish(at: 0.6) as CFURL, nil)!
        let delays: [Double] = (0..<CGImageSourceGetCount(gifSource)).map { index in
            let properties = CGImageSourceCopyPropertiesAtIndex(gifSource, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            return gif?[kCGImagePropertyGIFDelayTime] as? Double ?? -1
        }
        check(delays.count == 3 && zip(delays, [0.1, 0.2, 0.3]).allSatisfy { abs($0 - $1) < 0.011 },
              "GIF keeps three frames with delays of 0.1, 0.2 and 0.3 seconds")
        archive.removeTemporaryFiles()
    }
    static func main() throws {
        try ToolbarLayoutChecks.run()
        let savedAutoSelect = UserDefaults.standard.object(forKey: "autoSelectAnnotations")
        UserDefaults.standard.set(false, forKey: "autoSelectAnnotations")
        defer { UserDefaults.standard.set(savedAutoSelect, forKey: "autoSelectAnnotations") }
        let savedLanguage = UserDefaults.standard.object(forKey: "appLanguage")
        UserDefaults.standard.set("en", forKey: "appLanguage")
        check(L("캡처") == "Capture" && L("기록 {0}/{1} · , 이전 / . 다음", 1, 3).contains("1/3"), "English UI and interpolation load from catalog")
        check(L("그룹: {0}", "{1}") == "Group: {1}", "localized interpolation preserves literal user placeholders")
        check(L("그룹: {0}", "캡처") == "Group: 캡처", "user text that matches a translation key is shown as typed")
        check(L("그룹: {0}", L("미지정")) == "Group: Ungrouped", "argument translated explicitly with L() is still translated")
        check(L("Promecapt 종료") == "Quit Promecapt", "English app menu quit item uses the standard macOS wording")
        UserDefaults.standard.set("ja", forKey: "appLanguage")
        check(L("저장") == "保存", "Japanese UI catalog loads")
        UserDefaults.standard.set("zh-Hans", forKey: "appLanguage")
        check(L("단축키") == "快捷键", "Simplified Chinese UI catalog loads")
        check(AppLanguage.resolved("auto", preferred: ["fr-FR"]) == "en" && AppLanguage.resolved("auto", preferred: ["ja-JP"]) == "ja", "system language resolves supported locales and English fallback")
        UserDefaults.standard.set("ko", forKey: "appLanguage")
        check(L("캡처") == "캡처" && DrawingTool.rectangle.rawValue == "사각형", "Korean UI and persisted annotation identifiers remain compatible")
        defer { UserDefaults.standard.set(savedLanguage, forKey: "appLanguage") }
        check(CapturePointerStyle.forMode(selectingRegion: true, selectingOCR: false) == .crosshair, "region selection requests crosshair")
        check(CapturePointerStyle.forMode(selectingRegion: false, selectingOCR: false) == .arrow, "annotation mode requests arrow")
        check(CapturePointerStyle.forMode(selectingRegion: false, selectingOCR: true) == .crosshair, "OCR region selection can request a crosshair explicitly")
        let targetWindow = NSRect(x: 10, y: 20, width: 500, height: 400)
        let button = CaptureTarget(rect: NSRect(x: 40, y: 50, width: 80, height: 30), label: "버튼")
        let group = CaptureTarget(rect: NSRect(x: 30, y: 40, width: 200, height: 100), label: "구역")
        let ordered = CaptureTargetGeometry.ordered(elements: [group, button, button, CaptureTarget(rect: targetWindow, label: "창")], window: targetWindow, point: NSPoint(x: 50, y: 60), bounds: NSRect(x: 0,y: 0,width: 1000,height: 800))
        check(ordered.map(\.label) == ["버튼", "구역", "창"], "auto target orders smallest control then ancestors and window, removes duplicate geometry")
        let tiny = CaptureTarget(rect: NSRect(x: 40, y: 50, width: 12, height: 12), label: "아이콘")
        let detailed = [tiny, button, group, CaptureTarget(rect: targetWindow, label: "창")]
        check(CaptureTargetDetail.fine.filter(detailed).first == tiny, "fine targeting retains tiny controls")
        check(CaptureTargetDetail.balanced.filter(detailed).first == button, "balanced targeting skips tiny controls but retains ordinary buttons")
        check(CaptureTargetDetail.large.filter(detailed).first == group, "large targeting skips buttons in favor of panels")
        check(CaptureTargetDetail.windows.filter(detailed).count == 1 && CaptureTargetDetail.windows.filter(detailed).first?.rect == targetWindow, "windows-only targeting preserves final window fallback")
        check(CaptureTargetGeometry.ordered(elements: [button], window: targetWindow, point: .zero, bounds: targetWindow).isEmpty, "auto target excludes windows outside pointer")
        let clipped = CaptureTargetGeometry.ordered(elements: [CaptureTarget(rect: NSRect(x: -20,y: -20,width: 100,height: 100), label: "구역")], window: NSRect(x: -50,y: -50,width: 300,height: 300), point: NSPoint(x: 20,y: 20), bounds: NSRect(x: 0,y: 0,width: 200,height: 200))
        check(clipped.first?.rect == NSRect(x: 0,y: 0,width: 80,height: 80), "auto target clips controls to visible screen and window")
        check(CaptureTargetGeometry.appKitRect(NSRect(x: -1920,y: 100,width: 100,height: 200), mainTop: 1080) == NSRect(x: -1920,y: 780,width: 100,height: 200), "auto target converts Quartz geometry on secondary screen")
        var targetCache = CaptureTargetCache()
        let cacheWindow = CaptureWindowTarget(rect: targetWindow, processID: 123)
        targetCache.remember([button, group], for: cacheWindow)
        check(targetCache.targets(at: NSPoint(x: 55,y: 60), window: cacheWindow, bounds: targetWindow).first == button, "moving within a detected button reuses geometry immediately")
        let sibling = CaptureTarget(rect: NSRect(x: 140,y: 50,width: 60,height: 30),label: "입력칸")
        targetCache.remember([sibling], for: cacheWindow)
        check(targetCache.targets(at: NSPoint(x: 150,y: 60), window: cacheWindow, bounds: targetWindow).first == sibling, "moving back to a sibling uses cached geometry without an AX round trip")
        check(targetCache.targets(at: NSPoint(x: 50,y: 60), window: cacheWindow, bounds: targetWindow).first == button, "new target discovery preserves earlier button geometry")
        check(targetCache.targets(at: NSPoint(x: 300,y: 300), window: cacheWindow, bounds: targetWindow).first?.label == "창", "leaving cached controls falls back to the current window")
        check(targetCache.targets(at: NSPoint(x: 50,y: 60), window: CaptureWindowTarget(rect: targetWindow, processID: 456), bounds: targetWindow).first?.label == "창", "cached geometry never leaks into a different application")
        let saveDate = Date(timeIntervalSince1970: 1_795_434_065)
        check(SaveFileName.suggested(extension: "png", date: saveDate, timeZone: TimeZone(identifier: "Asia/Seoul")!) == "Promecapt 2026-11-23 20.41.05.png", "save name uses a readable local date and time")
        check(SaveFileName.replacingExtension("receipt.JPEG", with: "tiff") == "receipt.tiff" && SaveFileName.replacingExtension("v1.2 notes", with: "png") == "v1.2 notes.png", "format change swaps only a known image extension")
        check(ImageSaveFormat.matching(extension: "JPG") == .jpeg && ImageSaveFormat.matching(extension: "gif") == nil, "save format follows the file extension")
        check(NumericStepper.parsedValue(" 12 ", min: 1, max: 32) == 12, "numeric thickness accepts direct integer entry")
        check(NumericStepper.parsedValue("99", min: 1, max: 32) == 32 && NumericStepper.parsedValue("-2", min: 1, max: 32) == 1, "numeric thickness input stays within supported range")
        check(NumericStepper.parsedValue("text", min: 1, max: 32) == nil && NumericStepper.parsedValue("1.5", min: 1, max: 32) == nil, "numeric control rejects invalid and fractional input")
        check(NumericStepper.parsedValue("80", min: 2, max: 80) == 80, "numeric effect strength uses the independent effect range")
        let image = Imaging.render(size: NSSize(width: 80, height: 40)) {
            NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 40, height: 40).fill()
            NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1).setFill(); NSRect(x: 40, y: 0, width: 40, height: 40).fill()
        }
        let png = Imaging.png(image)!
        let decoded = NSImage(data: png)!
        check(Imaging.bitmap(decoded)!.pixelsWide == 80 && Imaging.bitmap(decoded)!.pixelsHigh == 40, "PNG pixel dimensions")
        check(pixel(decoded, 10, 10) == "#FF0000" && pixel(decoded, 60, 10) == "#0000FF", "PNG pixel content (\(pixel(decoded, 10, 10)), \(pixel(decoded, 60, 10)))")
        let flip = Imaging.transformed(image, flipX: true)
        check(pixel(flip, 10, 10) == "#0000FF", "horizontal flip")
        let rotated = Imaging.transformed(image, quarterTurns: 1)
        check(rotated.size == NSSize(width: 40, height: 80), "rotation dimensions")
        check(pixel(Imaging.transformed(rotated, quarterTurns: -1), 10, 10) == "#FF0000", "rotation round trip")
        let crop = Imaging.crop(image, rect: NSRect(x: 40, y: 0, width: 40, height: 40))
        check(crop.size == NSSize(width: 40, height: 40) && pixel(crop, 10, 10) == "#0000FF", "crop coordinates")
        check(Imaging.crop(image, rect: .zero) === image, "empty crop is safe")
        check(Imaging.crop(image, rect: NSRect(x: 200, y: 200, width: 10, height: 10)) === image, "out-of-bounds crop is safe")
        check(Imaging.hex(Imaging.parseColor("  #2C77FF\n")!) == "#2C77FF", "HEX parsing")
        check(Imaging.parseColor("#GG0000") == nil && Imaging.parseColor("red") == nil, "reject invalid colors")
        var historyCursor = CaptureHistoryCursor()
        check(historyCursor.move(older: true, count: 0) == nil && historyCursor.index == -1, "empty capture history preserves current capture")
        check(historyCursor.move(older: true, count: 2) == 0 && historyCursor.move(older: true, count: 2) == 1, "comma browses newest history then older history")
        check(historyCursor.move(older: true, count: 2) == nil && historyCursor.index == 1, "oldest history does not wrap or reset")
        check(historyCursor.move(older: false, count: 2) == 0 && historyCursor.move(older: false, count: 2) == -1, "period returns through history to current capture")
        check(historyCursor.move(older: false, count: 2) == nil, "current capture is the forward boundary")
        if let screen = NSScreen.screens.first {
            let surface = CaptureSurface(screen: screen, image: Imaging.render(size: NSSize(width: 160,height: 100)) {})
            let state = CaptureHistoryLayout.place(image, in: surface)
            var area = CaptureSelection(bounds: NSRect(origin: .zero, size: screen.frame.size)); area.rect = state.1
            let restored = state.0.cropped(to: area.pixelRect(imageSize: state.0.base.size)).rendered()
            check(restored.size == image.size && pixel(restored, 10,10) == pixel(image,10,10), "history centered placement exports original pixel size and colors")
        }
        if let screen = NSScreen.screens.first {
            let large = Imaging.render(size: NSSize(width: 320,height: 200)) { NSColor.red.setFill(); NSRect(x: 0,y: 0,width: 320,height: 200).fill() }
            let state = CaptureHistoryLayout.place(large, in: CaptureSurface(screen: screen, image: Imaging.render(size: NSSize(width: 160,height: 100)) {}))
            var area = CaptureSelection(bounds: NSRect(origin: .zero,size: screen.frame.size)); area.rect = state.1
            check(state.0.cropped(to: area.pixelRect(imageSize: state.0.base.size)).base.size == large.size, "history larger than the screen retains original export resolution")
        }
        for display in [NSRect(x: -1920, y: 0, width: 1920, height: 1055),
                        NSRect(x: 0, y: 1100, width: 1600, height: 875),
                        NSRect(x: 1440, y: -900, width: 1280, height: 875)] {
            for region in [display.insetBy(dx: 1, dy: 1), NSRect(x: display.maxX - 80, y: display.minY + 5, width: 60, height: 40)] {
                let frame = GIFControlPlacement.frame(near: region, visibleFrame: display, size: NSSize(width: 340, height: 80))
                check(display.contains(frame), "GIF controls stay on the recording display including negative and vertical screen origins")
            }
        }
        let ocrClipboard = NSPasteboard.withUniqueName()
        defer { ocrClipboard.releaseGlobally() }
        let ocrResult = OCRResultController(parent: nil)
        let ocrScroll = ocrResult.window!.contentView!.subviews.compactMap { $0 as? NSScrollView }.first!
        let ocrText = ocrScroll.documentView as! NSTextView
        ocrText.string = "가나다 OCR"
        ocrText.setSelectedRange(NSRange(location: 1, length: 2))
        check(ocrResult.copyResult(selectionOnly: true, to: ocrClipboard) && ocrClipboard.string(forType: .string) == "나다", "OCR copy respects the selected Unicode text")
        check(ocrResult.copyResult(selectionOnly: false, to: ocrClipboard) && ocrClipboard.string(forType: .string) == "가나다 OCR", "OCR whole-copy ignores the text selection")
        ocrText.string = ""
        check(!ocrResult.copyResult(selectionOnly: true, to: ocrClipboard) && ocrClipboard.string(forType: .string) == "가나다 OCR", "empty OCR does not replace clipboard contents")
        let copyAllResult = OCRResultController(parent: nil)
        copyAllResult.clipboard = ocrClipboard
        var copiedCalls = 0
        copyAllResult.onCopied = { copiedCalls += 1 }
        copyAllResult.showWindow(nil)
        let copyAllText = copyAllResult.window!.contentView!.subviews.compactMap { $0 as? NSScrollView }.first!.documentView as! NSTextView
        copyAllText.string = "전체 OCR"
        copyAllText.setSelectedRange(NSRange(location: 0, length: 2))
        let copyAllButton = copyAllResult.window!.contentView!.subviews.compactMap { $0 as? NSButton }.first { $0.toolTip == L("인식 결과 전체를 텍스트로 복사") }!
        copyAllButton.isEnabled = true
        copyAllButton.performClick(nil)
        check(ocrClipboard.string(forType: .string) == "전체 OCR" && !copyAllResult.window!.isVisible, "Copy all writes the whole text and closes the OCR window")
        check(copiedCalls == 1, "Copy all reports the copy so a live capture can end")
        let closeResult = OCRResultController(parent: nil)
        var closeCalls = 0
        closeResult.onCopied = { closeCalls += 1 }
        closeResult.showWindow(nil)
        let closeButton = closeResult.window!.contentView!.subviews.compactMap { $0 as? NSButton }.first { $0.title == L("닫기") }!
        closeButton.performClick(nil)
        check(!closeResult.window!.isVisible && closeCalls == 0, "Close button closes only the OCR window without ending a capture")
        let copyEvent = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil, characters: "c", charactersIgnoringModifiers: "c", isARepeat: false, keyCode: 8)!
        var copyCalls = 0
        let ocrWindow = ocrResult.window as! OCRResultWindow
        ocrWindow.onCopy = { copyCalls += 1; return true }
        check(ocrWindow.performKeyEquivalent(with: copyEvent) && copyCalls == 1, "OCR window handles Command C before the text view copy action")
        let overlay = GIFRecordingRegion(frame: NSRect(x: 0,y: 0,width: 160,height: 100), region: NSRect(x: 20,y: 20,width: 80,height: 40))
        let overlaid = Imaging.render(size: NSSize(width: 160,height: 100)) {
            NSColor.green.setFill(); NSRect(x: 0,y: 0,width: 160,height: 100).fill()
            overlay.draw(overlay.bounds)
        }
        check(pixel(overlaid, 50, 60) == "#00FF00", "GIF recording overlay leaves the selected screen area transparent")
        let shaded = pixel(overlaid, 150, 90)
        check(shaded != "#00FF00" && shaded != "#000000" && shaded != "#FFFFFF", "GIF recording overlay dims outside while preserving underlying screen content")
        let native = GIFOptions(frameRate: 30, maxDimension: 0, duration: 60)
        check(native.pixelSize(for: NSRect(x: 0,y: 0,width: 800,height: 400), scale: 2) == NSSize(width: 1600,height: 800), "GIF original resolution preserves Retina pixels")
        check(GIFOptions(maxDimension: 640).pixelSize(for: NSRect(x: 0,y: 0,width: 800,height: 400), scale: 2) == NSSize(width: 640,height: 320), "GIF configured long edge preserves aspect ratio")
        check(GIFOptions(maxDimension: 1920).pixelSize(for: NSRect(x: 0,y: 0,width: 80,height: 40), scale: 1) == NSSize(width: 80,height: 40), "GIF resolution setting never upscales")
        check(GIFOptions(frameRate: 999, maxDimension: -1, duration: -1).frameRate == 10, "invalid GIF settings recover safe defaults")
        if let screen = NSScreen.main {
            let background = Imaging.render(size: NSSize(width: 160,height: 100)) {
                NSColor.green.setFill(); NSRect(x: 0,y: 0,width: 160,height: 100).fill()
                image.draw(in: NSRect(x: 20,y: 30,width: 80,height: 40))
            }
            let surface = CaptureSurface(screen: screen, image: background)
            let legacy = CaptureHistoryLayout.place(image, in: surface)
            check(pixel(legacy.0.base, 2, 2) == "#00FF00", "legacy history shows current desktop outside crop instead of black")
            let context = CaptureHistoryContext(image: background, selection: NSRect(x: 20,y: 30,width: 80,height: 40))
            let restored = CaptureHistoryLayout.place(CaptureHistoryItem(image: image, context: context), in: surface)
            var selection = CaptureSelection(bounds: NSRect(origin: .zero,size: screen.frame.size)); selection.rect = restored.1
            check(selection.pixelRect(imageSize: restored.0.base.size) == context.selection, "history restores original selection position and pixel bounds")
            check(pixel(restored.0.base, 2, 2) == "#00FF00", "history retains original full screen pixels outside selection")
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("PromecaptContextCheck-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: root) }
            let library = try Library(root: root)
            let entry = try library.add(image, context: context)
            library.flush()
            let reloaded = try Library(root: root)
            check(reloaded.historyItem(entry)?.context?.selection == context.selection && reloaded.historyItem(entry)?.context?.image.size == background.size, "history context and position survive disk reload")
            try reloaded.clearHistory()
            check(!FileManager.default.fileExists(atPath: reloaded.historyContextURL(entry).path), "clearing history also removes full screen context")
        }
        let gif = try GIFArchive()
        defer { gif.removeTemporaryFiles() }
        try gif.append(Imaging.bitmap(image)!.cgImage!, at: 0)
        try gif.append(Imaging.bitmap(flip)!.cgImage!, at: 0.2)
        let gifURL = try gif.finish(at: 0.7)
        let gifSource = CGImageSourceCreateWithURL(gifURL as CFURL, nil)!
        check(CGImageSourceGetCount(gifSource) == 2, "recorded GIF contains multiple decodable frames")
        let gifFrame = CGImageSourceCreateImageAtIndex(gifSource, 1, nil)!
        check(gifFrame.width == 80 && gifFrame.height == 40 && pixel(NSImage(cgImage: gifFrame,size: NSSize(width: 80,height: 40)),10,10) == "#0000FF", "GIF preserves frame size and changing content")
        let gifProperties = CGImageSourceCopyPropertiesAtIndex(gifSource, 1, nil)! as NSDictionary
        let gifDelay = (gifProperties[kCGImagePropertyGIFDictionary] as! NSDictionary)[kCGImagePropertyGIFDelayTime] as! Double
        check(abs(gifDelay - 0.5) < 0.02, "GIF holds final frame until recording stop time")
        let loop = (CGImageSourceCopyProperties(gifSource,nil)! as NSDictionary)[kCGImagePropertyGIFDictionary] as! NSDictionary
        check(loop[kCGImagePropertyGIFLoopCount] as? Int == 0, "GIF loops continuously")
        let gifData = try Data(contentsOf: gifURL)
        let clipboard = NSPasteboard.withUniqueName()
        try GIFMedia.copy(gifData, to: clipboard)
        check(clipboard.data(forType: GIFMedia.pasteboardType) == gifData, "GIF copy preserves original animated bytes")
        let attachment = URL(string: clipboard.string(forType: .fileURL)!)!
        let attachmentData = try Data(contentsOf: attachment)
        check(attachmentData == gifData, "GIF clipboard file attachment retains animation")
        clipboard.releaseGlobally(); try FileManager.default.removeItem(at: attachment)
        check(GIFMedia.poster(Data("not an image".utf8)) == nil, "GIF preview rejects corrupt media")
        let bounded = try GIFArchive(maxFrames: 2); defer { bounded.removeTemporaryFiles() }
        for time in [0.0, 0.1, 0.2] { try bounded.append(Imaging.bitmap(image)!.cgImage!, at: time) }
        check(bounded.atLimit && bounded.frames.count == 2, "GIF recording honors configured frame budget")
        _ = NSApplication.shared
        let animated = PinController(image: image); animated.setGIF(gifData)
        let pinRoot = FileManager.default.temporaryDirectory.appendingPathComponent("PromecaptGIFPinCheck-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pinRoot) }
        let pinLibrary = try Library(root: pinRoot); try pinLibrary.savePins([animated])
        let restoredPins = try pinLibrary.restorePins()
        check(restoredPins.first?.0.animated == true && pinLibrary.gifData(for: restoredPins[0].0) == gifData, "GIF pin persists animated bytes across restart")
        try pinLibrary.savePins([], keeping: restoredPins.map { $0.0 })
        let deferredPins = try pinLibrary.restorePins()
        check(deferredPins.count == 1 && pinLibrary.gifData(for: deferredPins[0].0) == gifData, "startup restoration disabled preserves existing pin records and media")
        animated.replace(image); try pinLibrary.savePins([animated])
        check(!FileManager.default.fileExists(atPath: pinRoot.appendingPathComponent("pins/\(animated.id.uuidString).gif").path), "replacing GIF pin cleans old animation file")
        animated.close()
        let emptyGIF = try GIFArchive(); defer { emptyGIF.removeTemporaryFiles() }
        do { _ = try emptyGIF.finish(at: 1); check(false, "empty GIF must fail") }
        catch { check(true, "empty recording never produces a corrupt GIF") }
        let canvas = CanvasView(image: image)
        canvas.commit(flip)
        canvas.undoEdit()
        check(pixel(canvas.image, 10, 10) == "#FF0000", "undo restores pixels")
        canvas.redoEdit()
        check(pixel(canvas.image, 10, 10) == "#0000FF", "redo restores pixels")
        let pattern = Imaging.render(size: NSSize(width: 80, height: 40)) {
            NSColor.white.setFill(); NSRect(x: 0, y: 0, width: 80, height: 40).fill()
            NSColor.black.setFill(); NSRect(x: 20, y: 10, width: 4, height: 20).fill()
        }
        for mosaic in [true, false] {
            let filtered = Imaging.filtered(pattern, rect: NSRect(x: 10, y: 5, width: 30, height: 30), mosaic: mosaic)
            check(pixel(filtered, 60, 20) == pixel(pattern, 60, 20), "\(mosaic ? "mosaic" : "blur") preserves outside region")
            check(Imaging.png(filtered) != Imaging.png(pattern), "\(mosaic ? "mosaic" : "blur") modifies selected region")
            let gentle = Imaging.filtered(pattern, rect: NSRect(x: 10, y: 5, width: 30, height: 30), mosaic: mosaic, strength: 3)
            let strong = Imaging.filtered(pattern, rect: NSRect(x: 10, y: 5, width: 30, height: 30), mosaic: mosaic, strength: 35)
            check(Imaging.png(gentle) != Imaging.png(strong), "\(mosaic ? "mosaic" : "blur") strength changes output pixels")
            check(pixel(strong, 60, 20) == pixel(pattern, 60, 20), "strong effect preserves pixels outside selection")
        }
        var wheel = ScrollSteps()
        check(wheel.consume(delta: 10, precise: false) == 1, "accelerated wheel detent changes one step")
        check(wheel.consume(delta: -20, precise: false) == -1, "accelerated reverse wheel detent changes one step")
        check(wheel.consume(delta: 0, precise: false) == 0, "horizontal or zero scrolling changes nothing")
        check(wheel.consume(delta: 8, precise: true, phase: .began) == 0, "trackpad tiny motion does not jump")
        check(wheel.consume(delta: 8, precise: true) == 0 && wheel.consume(delta: 8, precise: true) == 1, "trackpad accumulates deliberate movement")
        check(wheel.consume(delta: 120, precise: true) == 1, "large trackpad packet changes at most one step")
        check(wheel.consume(delta: 100, precise: true, momentum: .changed) == 0, "momentum does not continue adjusting after release")
        check(wheel.consume(delta: 23, precise: true) == 0 && wheel.consume(delta: -24, precise: true) == -1, "direction reversal discards the previous remainder")
        check(wheel.consume(delta: 23, precise: true) == 0 && wheel.consume(delta: 0, precise: true, phase: .ended) == 0 && wheel.consume(delta: 1, precise: true) == 0, "gesture end resets accumulated distance")
        wheel.reset()
        check(wheel.consume(delta: .infinity, precise: true) == 0, "invalid scroll values cannot change settings")
        let adjustable = CanvasView(image: image)
        adjustable.tool = .rectangle
        adjustable.adjustParameter(by: 3)
        check(adjustable.lineWidth == 7, "shape wheel adjustment changes thickness")
        adjustable.adjustParameter(by: -100)
        check(adjustable.lineWidth == 1, "shape thickness cannot fall below one pixel")
        adjustable.tool = .conceal
        adjustable.adjustParameter(by: 3)
        check(adjustable.effectStrength == 17 && adjustable.lineWidth == 1, "conceal strength is independent of line thickness")
        adjustable.adjustParameter(by: 100)
        check(adjustable.effectStrength == 80, "conceal strength is bounded")
        adjustable.concealStyle = .blackbox
        adjustable.adjustParameter(by: -5)
        check(adjustable.effectStrength == 80 && !adjustable.parameterIsEnabled, "blackbox remains opaque without strength adjustment")
        let layered = CanvasView(image: pattern)
        layered.tool = .rectangle
        let shape = AnnotationObject(tool: .rectangle, points: [NSPoint(x: 10, y: 5), NSPoint(x: 40, y: 30)],
            color: AnnotationColor(.systemRed), lineWidth: 4, strength: 14, concealStyle: .mosaic)
        layered.addAnnotation(shape)
        check(layered.selectedID == nil && layered.document.objects.count == 1 && layered.tool == .rectangle, "drawing finishes without auto-selecting or changing the drawing tool")
        layered.tool = .select; layered.selectAnnotation(shape.id)
        check(layered.tool == .select && layered.effectiveTool == .rectangle, "selection mode stays active while shape properties are available")
        check(Imaging.png(layered.document.base) == Imaging.png(pattern), "drawing never changes the source pixels")
        let beforeMove = Imaging.png(layered.image)
        layered.moveSelection(dx: 12, dy: 3)
        check(layered.selectedAnnotation!.bounds.origin == NSPoint(x: 22, y: 8), "selected annotation moves independently")
        layered.undoEdit()
        check(Imaging.png(layered.image) == beforeMove, "undo restores annotation geometry and output")
        layered.redoEdit()
        check(layered.selectedAnnotation!.bounds.origin == NSPoint(x: 22, y: 8), "redo restores object move")
        layered.resizeSelection(to: NSRect(x: 5, y: 5, width: 60, height: 25))
        check(layered.selectedAnnotation!.bounds == NSRect(x: 5, y: 5, width: 60, height: 25), "selected annotation supports resize handles")
        layered.lineWidth = 9; layered.color = .systemBlue
        check(layered.selectedAnnotation!.lineWidth == 9 && layered.selectedAnnotation!.color == AnnotationColor(.systemBlue), "selected shape accepts thickness and color changes")
        check(!shape.contains(NSPoint(x: 25, y: 17), tolerance: 1) && shape.contains(NSPoint(x: 10, y: 17), tolerance: 2), "shape hit testing distinguishes stroke from empty center")
        layered.deleteSelection()
        check(layered.document.objects.isEmpty && Imaging.png(layered.image) == Imaging.png(pattern), "deleting an annotation restores original pixels")
        layered.undoEdit()
        check(layered.document.objects.count == 1, "undo restores a deleted object")
        let encodedObjects = try JSONEncoder().encode(layered.document.objects)
        let decodedObjects = try JSONDecoder().decode([AnnotationObject].self, from: encodedObjects)
        check(decodedObjects == layered.document.objects, "editable annotations survive JSON round trip")
        let cropDocument = layered.document.cropped(to: NSRect(x: 3, y: 4, width: 70, height: 32))
        check(cropDocument.base.size == NSSize(width: 70, height: 32) && cropDocument.objects[0].bounds.origin == NSPoint(x: 2, y: 1), "capture crop preserves editable objects in local coordinates")
        let masked = CanvasView(image: pattern)
        var effect = shape; effect.tool = .conceal; effect.strength = 3
        masked.addAnnotation(effect)
        masked.selectAnnotation(effect.id)
        let gentleMask = Imaging.png(masked.image)
        masked.effectStrength = 35
        check(Imaging.png(masked.image) != gentleMask, "existing mosaic strength can be edited after drawing")
        masked.moveSelection(dx: 30, dy: 0)
        check(pixel(masked.image, 20, 20) == pixel(pattern, 20, 20), "moving mosaic recomputes from source and restores uncovered pixels")
        masked.concealStyle = .blackbox
        check(masked.selectedAnnotation!.concealStyle == .blackbox, "existing conceal object can switch masking mode")
        let textCanvas = CanvasView(image: pattern)
        textCanvas.tool = .text
        textCanvas.beginText(at: NSPoint(x: 5, y: 5))
        textCanvas.activeTextInput?.stringValue = "한글 Promecapt"
        textCanvas.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification))
        check(textCanvas.activeTextInput != nil, "temporary text focus changes do not discard input")
        textCanvas.flushText()
        check(textCanvas.document.objects.first?.text == "한글 Promecapt" && textCanvas.document.objects.first?.tool == .text, "text input commits a selectable text object")
        let written = textCanvas.document.objects[0]
        textCanvas.beginText(at: written.bounds.origin, editing: written)
        textCanvas.activeTextInput?.stringValue = "수정한 글씨"
        textCanvas.flushText()
        check(textCanvas.document.objects.count == 1 && textCanvas.document.objects[0].text == "수정한 글씨", "editing text replaces the existing object without duplication")
        textCanvas.undoEdit()
        check(textCanvas.document.objects[0].text == "한글 Promecapt", "undo restores prior text content")
        let badges = CanvasView(image: pattern)
        badges.tool = .number
        badges.addNumber(at: NSPoint(x: 20, y: 20)); badges.addNumber(at: NSPoint(x: 60, y: 20))
        check(badges.document.objects.map(\.text) == ["1", "2"] && badges.nextNumber == 3, "number tool inserts consecutive circular badges")
        check(badges.document.objects[0].bounds.width == badges.document.objects[0].bounds.height, "number badge has circular geometry")
        let badgeData = try JSONEncoder().encode(badges.document.objects)
        let badgeObjects = try JSONDecoder().decode([AnnotationObject].self, from: badgeData)
        let reloadedBadges = CanvasView(image: pattern); reloadedBadges.load(AnnotationDocument(base: pattern, objects: badgeObjects))
        check(reloadedBadges.nextNumber == 3 && Imaging.png(reloadedBadges.image) == Imaging.png(badges.image), "number badges preserve appearance and next number after reload")
        check(badges.selectedID == nil, "consecutive number badges do not enter automatic resize mode")
        UserDefaults.standard.removeObject(forKey: "autoSelectAnnotations")
        let autoSelected = CanvasView(image: pattern)
        autoSelected.tool = .rectangle
        autoSelected.addAnnotation(shape)
        check(autoSelected.selectedID == shape.id && autoSelected.tool == .rectangle, "new annotations expose editable handles without replacing the drawing tool")
        let continuous = CanvasView(image: NSImage(size: NSSize(width: 100, height: 100)))
        continuous.frame = NSRect(x: 0, y: 0, width: 100, height: 100)
        continuous.contentInset = 0; continuous.tool = .rectangle
        func mouse(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        func stroke(_ start: NSPoint, _ end: NSPoint) {
            continuous.mouseDown(with: mouse(.leftMouseDown, start))
            continuous.mouseDragged(with: mouse(.leftMouseDragged, end))
            continuous.mouseUp(with: mouse(.leftMouseUp, end))
        }
        stroke(NSPoint(x: 10, y: 10), NSPoint(x: 30, y: 30))
        check(continuous.document.objects.count == 1 && continuous.selectedID != nil && continuous.tool == .rectangle, "first stroke selects only its object and keeps rectangle active")
        stroke(NSPoint(x: 55, y: 55), NSPoint(x: 75, y: 75))
        check(continuous.document.objects.count == 2 && continuous.tool == .rectangle, "second background stroke draws another rectangle without reselecting the tool")
        stroke(NSPoint(x: 75, y: 75), NSPoint(x: 85, y: 85))
        check(continuous.document.objects.count == 2 && continuous.selectedAnnotation?.bounds.maxX == 85 && continuous.tool == .rectangle, "freshly selected handles remain editable without replacing the drawing tool")
        continuous.undoEdit(); continuous.redoEdit()
        check(continuous.tool == .rectangle, "undo and redo preserve the chosen drawing tool")
        continuous.beginOCRSelection { _ in }; continuous.cancelOCRSelection()
        check(continuous.tool == .rectangle, "OCR completion/cancel preserves the drawing tool")
        autoSelected.moveSelection(dx: 3, dy: 2)
        check(autoSelected.selectedAnnotation?.bounds.origin == NSPoint(x: 13, y: 7), "auto-selected shape can be adjusted immediately")
        autoSelected.color = .systemBlue
        check(autoSelected.selectedAnnotation?.color == AnnotationColor(.systemBlue), "auto-selected shape accepts immediate style edits")
        let autoText = CanvasView(image: pattern)
        autoText.tool = .text; autoText.beginText(at: NSPoint(x: 5, y: 5))
        autoText.activeTextInput?.stringValue = "Auto select"; autoText.flushText()
        check(autoText.selectedAnnotation?.tool == .text && autoText.tool == .text, "confirmed text is selected while the text tool remains active")
        UserDefaults.standard.set(false, forKey: "autoSelectAnnotations")
        autoSelected.tool = .rectangle
        let following = AnnotationObject(tool: .rectangle, points: [NSPoint(x: 1, y: 1), NSPoint(x: 8, y: 8)], color: AnnotationColor(.systemRed), lineWidth: 4, strength: 14, concealStyle: .mosaic)
        autoSelected.addAnnotation(following)
        check(autoSelected.selectedID == nil && autoSelected.tool == .rectangle, "turning automatic selection off preserves continuous drawing")
        let ocrCanvas = CanvasView(image: image)
        ocrCanvas.tool = .rectangle
        var ocrSize = NSSize.zero
        ocrCanvas.beginOCRSelection(in: NSRect(x: 40, y: 0, width: 40, height: 40)) { ocrSize = $0.size }
        let ocrImage = ocrCanvas.completeOCRSelection(NSRect(x: 45, y: 5, width: 20, height: 20))!
        check(ocrSize == NSSize(width: 20, height: 20) && pixel(ocrImage, 10, 10) == "#0000FF", "OCR receives only the dragged image region")
        check(!ocrCanvas.isSelectingOCR && ocrCanvas.tool == .rectangle && ocrCanvas.document.objects.isEmpty, "OCR region selection preserves drawing mode and document")
        ocrCanvas.beginOCRSelection(in: NSRect(x: 40, y: 0, width: 40, height: 40)) { ocrSize = $0.size }
        let boundedOCR = ocrCanvas.completeOCRSelection(NSRect(x: 0, y: 0, width: 80, height: 40))!
        check(boundedOCR.size == NSSize(width: 40, height: 40), "OCR selection cannot escape the capture area")
        ocrCanvas.beginOCRSelection { ocrSize = $0.size }
        check(ocrCanvas.completeOCRSelection(NSRect(x: 0, y: 0, width: 1, height: 1)) == nil && ocrCanvas.isSelectingOCR, "tiny OCR selection allows retry without closing capture")
        check(ocrCanvas.cancelInteraction() && !ocrCanvas.isSelectingOCR && Imaging.png(ocrCanvas.image) == Imaging.png(image), "cancelling OCR selection preserves source image")
        let fullOCR = ocrCanvas.ocrImage(in: NSRect(x: 12, y: 8, width: 10, height: 6))
        check(fullOCR.size == NSSize(width: 10, height: 6) && !ocrCanvas.isSelectingOCR && ocrCanvas.tool == .rectangle, "whole capture OCR extracts even a tiny selection without another drag or tool change")
        let constraintBounds = NSRect(x: 0, y: 0, width: 800, height: 600)
        for end in [NSPoint(x: 750, y: 500), NSPoint(x: 0, y: 0), NSPoint(x: 900, y: -30)] {
            var square = CaptureSelection(bounds: constraintBounds)
            square.begin(at: NSPoint(x: 400, y: 300))
            square.update(to: end, constraint: .square)
            check(square.rect.width == square.rect.height && constraintBounds.contains(square.rect), "square drag keeps ratio in either direction and at screen edges")
        }
        for handle in CaptureSelection.Handle.allCases {
            var aspect = CaptureSelection(bounds: constraintBounds)
            aspect.rect = NSRect(x: 200, y: 200, width: 200, height: 100)
            aspect.begin(at: aspect.point(for: handle))
            aspect.update(to: NSPoint(x: 790, y: 590), constraint: .aspect)
            check(abs(aspect.rect.width / aspect.rect.height - 2) < 0.001 && constraintBounds.contains(aspect.rect), "all resize handles preserve starting aspect ratio and screen bounds")
        }
        var released = CaptureSelection(bounds: constraintBounds)
        released.begin(at: NSPoint(x: 100, y: 100))
        released.update(to: NSPoint(x: 220, y: 150), constraint: .square)
        released.update(to: NSPoint(x: 220, y: 150))
        check(released.rect.size == NSSize(width: 120, height: 50), "releasing drag constraint restores free pointer geometry")
        var moving = CaptureSelection(bounds: constraintBounds)
        moving.rect = NSRect(x: 100, y: 100, width: 200, height: 100)
        moving.begin(at: NSPoint(x: 150, y: 150))
        moving.update(to: NSPoint(x: 180, y: 180), constraint: .square)
        check(moving.rect.size == NSSize(width: 200, height: 100), "modifier constraints do not resize a moving selection")
        check(CaptureSizeControl.parsed("640", "480") == NSSize(width: 640, height: 480), "capture dimensions accept explicit pixel sizes")
        check(CaptureSizeControl.parsed("-1", "480") == nil && CaptureSizeControl.parsed("abc", "480") == nil && CaptureSizeControl.parsed("999999999999999999999999", "480") == nil, "invalid capture dimensions are rejected without overflow")
        var precise = CaptureSelection(bounds: NSRect(x: 0, y: 0, width: 800, height: 600))
        precise.rect = NSRect(x: 100, y: 200, width: 200, height: 100)
        precise.resizePixels(to: NSSize(width: 640, height: 480), imageSize: NSSize(width: 1600, height: 1200))
        check(precise.rect == NSRect(x: 100, y: 60, width: 320, height: 240), "pixel resize preserves upper-left anchor with Retina conversion")
        precise.resizePixels(to: NSSize(width: 5000, height: 5000), imageSize: NSSize(width: 1600, height: 1200))
        check(precise.rect == precise.bounds, "oversized capture input clamps to the full display")
        precise.resizePixels(to: NSSize(width: 1, height: 1), imageSize: NSSize(width: 1600, height: 1200))
        check(precise.isValid && precise.pixelRect(imageSize: NSSize(width: 1600, height: 1200)).size == NSSize(width: 4, height: 4), "tiny dimensions retain the minimum selectable region")
        var selection = CaptureSelection(bounds: NSRect(x: 0, y: 0, width: 800, height: 600))
        selection.begin(at: NSPoint(x: 200, y: 150))
        selection.update(to: NSPoint(x: 100, y: 50))
        check(selection.rect == NSRect(x: 100, y: 50, width: 100, height: 100), "reverse direction selection")
        check(selection.pixelRect(imageSize: NSSize(width: 1600, height: 1200)) == NSRect(x: 200, y: 100, width: 200, height: 200), "Retina selection conversion")
        selection.begin(at: NSPoint(x: 150, y: 100))
        selection.update(to: NSPoint(x: 790, y: 590))
        check(selection.rect == NSRect(x: 700, y: 500, width: 100, height: 100), "moving selection clamps to screen")
        selection.begin(at: NSPoint(x: 700, y: 500))
        selection.update(to: NSPoint(x: 650, y: 450))
        check(selection.rect == NSRect(x: 650, y: 450, width: 150, height: 150), "resize keeps opposite corner fixed")
        selection.nudge(dx: -0.5, dy: 0.5, resize: false)
        check(selection.rect.minX == 649.5 && selection.rect.minY == 450, "single pixel move at display edge")
        selection.nudge(dx: -1, dy: -1, resize: true)
        check(selection.rect.size == NSSize(width: 149, height: 149), "keyboard resizes selection")
        check(CaptureSelection.Handle.allCases.allSatisfy { selection.handle(at: selection.point(for: $0)) == $0 }, "all eight resize handles")
        check(ImageKeyboardCommand.resolve(keyCode: 8, flags: .command) == .copy, "Cmd-C uses hardware C key independently of input language")
        check(ImageKeyboardCommand.resolve(keyCode: 6, flags: [.command,.shift]) == .redo, "Cmd-Shift-Z resolves redo")
        check(ImageKeyboardCommand.resolve(keyCode: 8, flags: []) == nil, "plain typing does not trigger copy")
        let privateBoard = NSPasteboard(name: NSPasteboard.Name("PromecaptChecks-\(UUID().uuidString)"))
        check(copyImage(image, to: privateBoard), "image clipboard write succeeds")
        check(privateBoard.types?.contains(.png) == true && privateBoard.types?.contains(.tiff) == true, "clipboard advertises PNG and TIFF")
        let pasted = NSImage(pasteboard: privateBoard)!
        check(Imaging.bitmap(pasted)!.pixelsWide == 80 && Imaging.bitmap(pasted)!.pixelsHigh == 40, "clipboard round trip preserves selected dimensions")
        check(pixel(pasted, 10, 10) == "#FF0000", "clipboard preserves image pixels")
        privateBoard.releaseGlobally()
        let custom = Shortcut(keyCode: 12, flags: [.control,.option,.shift,.command])
        check(custom.display == "⌃⌥⇧⌘Q", "custom shortcut displays all modifiers")
        check(custom.carbonModifiers != 0 && custom.isValid, "custom shortcut converts to global registration modifiers")
        check(!Shortcut(keyCode: 8, flags: []).isValid, "unmodified typing cannot become a global shortcut")
        check(!Shortcut(keyCode: 8, flags: .command).isValid, "global shortcuts cannot swallow standard Cmd-C")
        let f1 = Shortcut.functionKey(1)!
        check(f1.keyCode == 122 && f1.modifiers == 0 && f1.display == "F1" && f1.isValid, "F1 picker creates a bare F1 binding")
        check(Shortcut(keyCode: 122, flags: [.function]) == f1, "Fn modifier does not turn F1 into a different shortcut")
        check(Set((1...20).compactMap(Shortcut.functionKey)).count == 20 && (1...20).allSatisfy { Shortcut.functionKey($0)!.isValid }, "all twenty function keys are unique valid bindings")
        check(Shortcut.functionKey(0) == nil && Shortcut.functionKey(21) == nil, "function key picker rejects invalid choices")
        check(ShortcutPreferences.duplicate(in: [.capture: custom, .paste: custom]) != nil, "duplicate shortcuts are rejected")
        let oldProfile = UserDefaults.standard.object(forKey: "hotkeyProfile")
        let oldCustom = UserDefaults.standard.object(forKey: ShortcutPreferences.customKey)
        ShortcutPreferences.saveCustom([.capture: custom])
        check(ShortcutPreferences.bindings()[.capture] == custom && ShortcutPreferences.bindings()[.paste] == nil, "custom shortcuts survive persistence and preserve disabled actions")
        UserDefaults.standard.set(oldProfile, forKey: "hotkeyProfile")
        UserDefaults.standard.set(oldCustom, forKey: ShortcutPreferences.customKey)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("PromecaptChecks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: "historyLimit")
        defer { defaults.set(previous, forKey: "historyLimit") }
        defaults.set(2, forKey: "historyLimit")
        let library = try Library(root: root)
        let pinRecord = PinRecord(id: UUID(), x: 0, y: 0, width: 80, height: 40, opacity: 1, group: "", annotations: layered.document.objects)
        try Imaging.png(layered.document.base)!.write(to: root.appendingPathComponent("pins/\(pinRecord.id.uuidString)-base.png"))
        let restoredDocument = library.annotationDocument(for: pinRecord)
        check(restoredDocument?.objects == layered.document.objects && Imaging.png(restoredDocument!.rendered()) == Imaging.png(layered.image), "pin metadata reload preserves selectable objects and output")
        var legacyRecord = pinRecord; legacyRecord.annotations = nil
        let legacyData = try JSONEncoder().encode(legacyRecord)
        let legacyDecoded = try JSONDecoder().decode(PinRecord.self, from: legacyData)
        check(legacyDecoded.annotations == nil && library.annotationDocument(for: legacyDecoded) == nil, "legacy bitmap pins remain compatible without annotation metadata")
        let first = try library.add(image)
        try library.add(image)
        let last = try library.add(flip)
        library.flush()
        check(library.entries.count == 2 && library.entries.first?.id == last.id, "history retention")
        check(!FileManager.default.fileExists(atPath: library.historyURL(first).path), "expired image removal")
        let reload = try Library(root: root)
        check(reload.entries.first?.id == last.id && reload.image(last) != nil, "history survives reload")
        try reload.clearHistory()
        let empty = try Library(root: root)
        check(empty.entries.isEmpty, "clear history persists")
        // Damaged indexes are set aside and rebuilt from the saved images.
        let kept = try empty.add(image); empty.flush()
        check(empty.thumbnail(kept).map { $0.size.width <= 56 && $0.size.height <= 36 } == true, "history thumbnail fits the menu preview box")
        try Data("not json".utf8).write(to: root.appendingPathComponent("history.json"))
        let recovered = try Library(root: root)
        check(recovered.entries.map(\.id) == [kept.id] && recovered.image(kept) != nil, "damaged history index is rebuilt from saved captures")
        let quarantined = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix("history.corrupt-") }
        check(quarantined.count == 1, "damaged history index is kept beside the library")
        let helpSafe = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let helpFrame = NSRect(x: 12, y: 12, width: 330, height: 328)
        check(CaptureHelpPlacement.dodgeOrigin(frame: helpFrame, pointer: NSPoint(x: 700, y: 450), safe: helpSafe) == nil,
              "shortcut panel stays put while the pointer is elsewhere")
        let dodged = CaptureHelpPlacement.dodgeOrigin(frame: helpFrame, pointer: NSPoint(x: 100, y: 100), safe: helpSafe)
        check(dodged == NSPoint(x: 1440 - 12 - 330, y: 900 - 12 - 328), "shortcut panel jumps to the corner farthest from the pointer")
        check(CaptureHelpPlacement.dodgeOrigin(frame: helpFrame, pointer: NSPoint(x: 350, y: 200), safe: helpSafe) != nil,
              "shortcut panel moves before the pointer reaches its edge")
        let clearOfSelection = CaptureHelpPlacement.dodgeOrigin(frame: helpFrame, pointer: NSPoint(x: 100, y: 100), safe: helpSafe,
            avoid: NSRect(x: 900, y: 400, width: 500, height: 480))
        check(clearOfSelection.map { !NSRect(origin: $0, size: helpFrame.size).intersects(NSRect(x: 900, y: 400, width: 500, height: 480)) } == true,
              "shortcut panel prefers a corner that does not cover the selection")
        if let dodged {
            check(CaptureHelpPlacement.dodgeOrigin(frame: NSRect(origin: dodged, size: helpFrame.size), pointer: NSPoint(x: 100, y: 100), safe: helpSafe) == nil,
                  "moved shortcut panel stays clear of the pointer")
        }
        let dockSafe = CaptureHelpPlacement.localSafeRect(visibleFrame: NSRect(x: -1920, y: -130, width: 1920, height: 1010),
            screenFrame: NSRect(x: -1920, y: -200, width: 1920, height: 1080), bounds: NSRect(x: 0, y: 0, width: 1920, height: 1080))
        check(dockSafe == NSRect(x: 0, y: 70, width: 1920, height: 1010), "shortcut panel safe area follows a secondary display at negative coordinates")
        let dockFrame = NSRect(x: 12, y: 82, width: 330, height: 328)
        let dockDodge = CaptureHelpPlacement.dodgeOrigin(frame: dockFrame, pointer: NSPoint(x: 60, y: 120), safe: dockSafe)
        check(dockDodge == NSPoint(x: 1920 - 12 - 330, y: 1080 - 12 - 328), "shortcut panel dodges within the visible area above the Dock")
        check(CaptureHelpPlacement.dodgeOrigin(frame: helpFrame, pointer: NSPoint(x: 0, y: 0), safe: helpSafe) != nil,
              "shortcut panel moves when the pointer reaches the screen edge beside it")
        let everywhere = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let covered = CaptureHelpPlacement.dodgeOrigin(frame: helpFrame, pointer: NSPoint(x: 100, y: 100), safe: helpSafe, avoid: everywhere)
        check(covered.map { !NSRect(origin: $0, size: helpFrame.size).insetBy(dx: -12, dy: -12).contains(NSPoint(x: 100, y: 100)) } == true,
              "shortcut panel still leaves the pointer when the selection covers every corner")
        let collapsedFrame = NSRect(x: 12, y: 12, width: 330, height: 32)
        check(CaptureHelpPlacement.dodgeOrigin(frame: collapsedFrame, pointer: NSPoint(x: 150, y: 30), safe: helpSafe) == NSPoint(x: 1440 - 12 - 330, y: 900 - 12 - 32),
              "collapsed shortcut panel dodges to the far corner")
        check(CaptureHelpPlacement.dodgeOrigin(frame: NSRect(x: 12, y: 12, width: 330, height: 328), pointer: NSPoint(x: 180, y: 180),
              safe: NSRect(x: 0, y: 0, width: 360, height: 360)) == nil,
              "shortcut panel does not jump when no corner is clear of the pointer")
        let topFrame = NSRect(x: 1098, y: 560, width: 330, height: 328)
        check(CaptureHelpPlacement.resizedOrigin(frame: topFrame, to: NSSize(width: 330, height: 32), safe: helpSafe) == NSPoint(x: 1098, y: 856),
              "collapsing a shortcut panel in a top corner keeps its header in place")
        check(CaptureHelpPlacement.resizedOrigin(frame: NSRect(x: 1098, y: 856, width: 330, height: 32), to: NSSize(width: 330, height: 328), safe: helpSafe) == NSPoint(x: 1098, y: 560),
              "expanding a shortcut panel in a top corner grows downward")
        check(CaptureHelpPlacement.resizedOrigin(frame: helpFrame, to: NSSize(width: 330, height: 32), safe: helpSafe) == NSPoint(x: 12, y: 12),
              "collapsing a shortcut panel in a bottom corner keeps its bottom edge")
        let retinaBitmap = Imaging.render(size: NSSize(width: 200, height: 120)) {}
        let retinaPin = PinController(image: retinaBitmap, pixelScale: 2)
        check(retinaPin.pointSize == NSSize(width: 100, height: 60) && retinaPin.window?.contentLayoutRect.size == NSSize(width: 100, height: 60),
              "Retina bitmap pin opens at its on-screen point size, not its pixel count")
        retinaPin.window?.setContentSize(NSSize(width: 40, height: 24)); retinaPin.actualSize()
        check(retinaPin.window?.contentLayoutRect.size == NSSize(width: 100, height: 60), "original size restores the Retina point size")
        let cardPin = PinController(image: retinaBitmap, pixelScale: 1)
        check(cardPin.window?.contentLayoutRect.size == NSSize(width: 200, height: 120), "point-sized cards keep one pixel per point")
        retinaPin.close(); cardPin.close()
        let stablePin = PinController(image: image)
        try recovered.savePins([stablePin])
        let pinFile = root.appendingPathComponent("pins/\(stablePin.id.uuidString).png")
        let firstWrite = try FileManager.default.attributesOfItem(atPath: pinFile.path)[.modificationDate] as? Date
        Thread.sleep(forTimeInterval: 1.1)
        stablePin.window?.setFrameOrigin(NSPoint(x: 40, y: 40)); try recovered.savePins([stablePin])
        let afterMove = try FileManager.default.attributesOfItem(atPath: pinFile.path)[.modificationDate] as? Date
        check(afterMove == firstWrite, "moving a pin does not rewrite its image")
        stablePin.replace(flip); try recovered.savePins([stablePin])
        let afterEdit = try FileManager.default.attributesOfItem(atPath: pinFile.path)[.modificationDate] as? Date
        check(afterEdit != firstWrite, "changed pin content is written again")
        try Data("{".utf8).write(to: root.appendingPathComponent("pins.json"))
        let rebuiltPins = try Library(root: root).restorePins()
        check(rebuiltPins.map { $0.0.id } == [stablePin.id], "damaged pin index is rebuilt instead of discarding pin images")
        check(FileManager.default.fileExists(atPath: pinFile.path), "pin image survives a damaged index")
        stablePin.close()
        colorPickerChecks()
        imagingAndRenderChecks()
        print("\(count) checks passed")
        if let index = CommandLine.arguments.firstIndex(of: "--fixture"), CommandLine.arguments.count > index + 1 {
            let demo = Imaging.render(size: NSSize(width: 960, height: 540)) {
                NSColor(calibratedRed: 0.06, green: 0.1, blue: 0.16, alpha: 1).setFill()
                NSRect(x: 0, y: 0, width: 960, height: 540).fill()
                ("promepaste" as NSString).draw(at: NSPoint(x: 60, y: 340), withAttributes: [
                    .font: NSFont.systemFont(ofSize: 72, weight: .bold), .foregroundColor: NSColor.white])
                ("Capture. Annotate. Pin." as NSString).draw(at: NSPoint(x: 64, y: 270), withAttributes: [
                    .font: NSFont.systemFont(ofSize: 32), .foregroundColor: NSColor.systemMint])
                ("Built for your everyday work." as NSString).draw(at: NSPoint(x: 64, y: 100), withAttributes: [
                    .font: NSFont.systemFont(ofSize: 24), .foregroundColor: NSColor.lightGray])
            }
            try Imaging.png(demo)!.write(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
        }
    }
}

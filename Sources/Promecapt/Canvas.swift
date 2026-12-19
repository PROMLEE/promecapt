import AppKit

final class CanvasView: NSView, NSTextFieldDelegate {
    private(set) var document: AnnotationDocument
    private var renderedImage: NSImage?
    /// A composition of the first `objects.count` objects over `base`, reused by `renderDocument`.
    private struct RenderedPrefix { let base: NSImage; let objects: [AnnotationObject]; let image: NSImage }
    private var prefixCache: RenderedPrefix?
    private var dragPrefix: RenderedPrefix?
    var image: NSImage {
        if let renderedImage { return renderedImage }
        let result = renderDocument(); renderedImage = result; return result
    }
    var contentInset: CGFloat = 24
    var acceptsDrawingAt: ((NSPoint) -> Bool)?
    var onChange: (() -> Void)?
    var onParametersChange: (() -> Void)?
    var onShortcut: ((NSEvent) -> Bool)?
    var onCopy: (() -> Void)?
    private(set) var selectedID: UUID?
    var selectedAnnotation: AnnotationObject? { document.objects.first { $0.id == selectedID } }
    var effectiveTool: DrawingTool { selectedAnnotation?.tool ?? tool }
    private var currentTool: DrawingTool = .pencil
    var tool: DrawingTool {
        get { currentTool }
        set {
            if isSelectingOCR { cancelOCRSelection() }
            if isPickingColor { cancelColorPick() }
            parameterScroll.reset()
            currentTool = newValue; if newValue != .select { selectedID = nil }; refreshParameters()
        }
    }
    private(set) var isSelectingOCR = false
    private var ocrLimit = NSRect.zero
    private var ocrCompletion: ((NSImage) -> Void)?
    private(set) var isPickingColor = false
    var onPickColor: ((String) -> Void)?
    private var pickSnapshot: NSImage?
    private var pickBitmap: NSBitmapImageRep?
    private var hoverLocal: NSPoint?
    private var hoverHex: String?
    private var hoverPatch: [PixelSample] = []
    private var colorTrackingArea: NSTrackingArea?
    func beginColorPick() {
        guard !isPickingColor else { return }
        flushText()
        if isSelectingOCR { cancelOCRSelection() }
        selectAnnotation(nil); points = []
        let snapshot = image
        pickSnapshot = snapshot
        pickBitmap = Imaging.bitmap(snapshot)
        hoverLocal = nil; hoverHex = nil; hoverPatch = []
        isPickingColor = true
        window?.acceptsMouseMovedEvents = true
        refreshParameters()
        window?.makeFirstResponder(self)
    }
    func cancelColorPick() {
        guard isPickingColor else { return }
        isPickingColor = false
        pickSnapshot = nil; pickBitmap = nil
        hoverLocal = nil; hoverHex = nil; hoverPatch = []
        refreshParameters()
    }
    func toggleColorPick() {
        if isPickingColor { cancelColorPick() } else { beginColorPick() }
    }
    func ocrImage(in rect: NSRect) -> NSImage {
        flushText()
        return Imaging.crop(image, rect: rect.intersection(NSRect(origin: .zero, size: image.size)))
    }
    func beginOCRSelection(in rect: NSRect? = nil, completion: @escaping (NSImage) -> Void) {
        flushText()
        if isPickingColor { cancelColorPick() }
        if isSelectingOCR { cancelOCRSelection(); return }
        selectAnnotation(nil); points = []
        ocrLimit = (rect ?? NSRect(origin: .zero, size: document.base.size)).intersection(NSRect(origin: .zero, size: document.base.size))
        ocrCompletion = completion; isSelectingOCR = true; refreshParameters()
        window?.makeFirstResponder(self)
    }
    func cancelOCRSelection() {
        isSelectingOCR = false; ocrCompletion = nil; points = []; refreshParameters()
    }
    @discardableResult func completeOCRSelection(_ rect: NSRect) -> NSImage? {
        guard isSelectingOCR else { return nil }
        let area = rect.integral.intersection(ocrLimit)
        guard area.width >= 4, area.height >= 4 else { points = []; needsDisplay = true; return nil }
        let output = Imaging.crop(image, rect: area), completion = ocrCompletion
        cancelOCRSelection(); completion?(output)
        return output
    }
    private var currentColor: NSColor = .systemRed
    var color: NSColor {
        get { currentColor }
        set { currentColor = newValue; updateSelected { $0.color = AnnotationColor(newValue) }; refreshParameters() }
    }
    private var currentWidth: CGFloat = 4
    var lineWidth: CGFloat {
        get { currentWidth }
        set { currentWidth = newValue; updateSelected { $0.lineWidth = newValue }; refreshParameters() }
    }
    private var currentStrength: CGFloat = 14
    var effectStrength: CGFloat {
        get { currentStrength }
        set { currentStrength = newValue; updateSelected { $0.strength = newValue }; refreshParameters() }
    }
    private var currentConcealStyle: ConcealStyle = .mosaic
    var concealStyle: ConcealStyle {
        get { currentConcealStyle }
        set { currentConcealStyle = newValue; updateSelected { if $0.tool == .conceal { $0.concealStyle = newValue } }; refreshParameters() }
    }
    var parameterValue: CGFloat { effectiveTool == .conceal ? effectStrength : lineWidth }
    var parameterIsEnabled: Bool { effectiveTool != .select && effectiveTool != .crop && !(effectiveTool == .conceal && concealStyle == .blackbox) }
    var colorIsEnabled: Bool { ![DrawingTool.select, .crop, .conceal].contains(effectiveTool) }
    private var parameterScroll = ScrollSteps()
    private(set) var activeTextInput: NSTextField?
    private var textPosition: NSPoint = .zero
    private var textEditingID: UUID?
    private var textPanel: AnnotationTextPanel?
    var nextNumber: Int { (document.objects.filter { $0.tool == .number }.compactMap { Int($0.text) }.max() ?? 0) + 1 }
    func addNumber(at point: NSPoint) {
        var object = makeObject([point], text: String(nextNumber)); object.tool = .number
        addAnnotation(object)
    }
    private var previous: [(AnnotationDocument, UUID?)] = []
    private var future: [(AnnotationDocument, UUID?)] = []
    private var points: [NSPoint] = []
    private var draggingObject: AnnotationObject?
    private var dragStart: NSPoint = .zero
    private var resizeHandle: CaptureSelection.Handle?
    private var dragSnapshot: (AnnotationDocument, UUID?)?
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { isPickingColor || super.acceptsFirstMouse(for: event) }

    init(image: NSImage) {
        document = AnnotationDocument(base: image)
        super.init(frame: .zero)
        setAccessibilityLabel(L("주석 캔버스. 클릭하여 선택, 드래그하여 이동, 핸들로 크기 조절, Delete로 삭제"))
    }
    required init?(coder: NSCoder) { fatalError() }
    func load(_ document: AnnotationDocument) {
        if isPickingColor { cancelColorPick() }
        parameterScroll.reset()
        self.document = document; selectedID = nil; previous = []; future = []; invalidate()
    }
    private func refreshParameters() { needsDisplay = true; window?.invalidateCursorRects(for: self); onParametersChange?() }
    override func resetCursorRects() {
        super.resetCursorRects()
        guard window?.isVisible == true else { return }
        if isSelectingOCR || isPickingColor { addCursorRect(imageRect, cursor: .crosshair) }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let colorTrackingArea { removeTrackingArea(colorTrackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area); colorTrackingArea = area
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
    }
    private func invalidate() { renderedImage = nil; needsDisplay = true; onChange?(); onParametersChange?() }
    /// Same result as `document.rendered()`, but starts from the longest cached prefix that still matches the objects.
    private func renderDocument() -> NSImage {
        let objects = document.objects
        let reusable = [prefixCache, dragPrefix].compactMap { $0 }
            .filter { $0.base === document.base && objects.starts(with: $0.objects) }
        let start = reusable.max { $0.objects.count < $1.objects.count }
        let result = objects.dropFirst(start?.objects.count ?? 0).reduce(start?.image ?? document.base) { $1.applying(to: $0) }
        prefixCache = RenderedPrefix(base: document.base, objects: objects, image: result)
        return result
    }
    /// Fixes the composition below the object at `index` for a drag, so each frame re-applies only that object and those above it.
    /// Skipped when a blur or mosaic sits above the object, because those filters must run on the full composition.
    func beginDragRendering(objectAt index: Int) {
        guard document.objects.indices.contains(index) else { return }
        guard !document.objects[(index + 1)...].contains(where: { $0.tool == .conceal && $0.concealStyle != .blackbox }) else {
            dragPrefix = nil; return
        }
        dragPrefix = RenderedPrefix(base: document.base, objects: Array(document.objects[..<index]), image: document.rendered(upTo: index))
    }
    private func checkpoint() {
        previous.append((document, selectedID))
        if previous.count > 50 { previous.removeFirst(previous.count - 50) }
        future = []
    }
    private func updateSelected(_ change: (inout AnnotationObject) -> Void) {
        guard let index = document.objects.firstIndex(where: { $0.id == selectedID }) else { return }
        var next = document.objects[index]; change(&next)
        guard next != document.objects[index] else { return }
        checkpoint(); document.objects[index] = next; invalidate()
    }
    func selectAnnotation(_ id: UUID?) {
        parameterScroll.reset()
        selectedID = document.objects.contains { $0.id == id } ? id : nil
        if let object = selectedAnnotation {
            currentWidth = object.lineWidth; currentStrength = object.strength
            currentColor = object.color.nsColor; currentConcealStyle = object.concealStyle
        }
        refreshParameters()
    }
    func addAnnotation(_ object: AnnotationObject) {
        checkpoint()
        document.objects.append(object)
        if UserDefaults.standard.object(forKey: DefaultsKey.autoSelectAnnotations) as? Bool ?? true {
            selectAnnotation(object.id)
        } else { selectedID = nil }
        invalidate()
    }
    func deleteSelection() {
        guard selectedAnnotation != nil else { return }
        checkpoint(); document.objects.removeAll { $0.id == selectedID }; selectedID = nil; invalidate()
    }
    func moveSelection(dx: CGFloat, dy: CGFloat) { updateSelected { $0.move(dx: dx, dy: dy) } }
    func resizeSelection(to rect: NSRect) { updateSelected { $0.resize(to: rect) } }
    func setParameter(_ value: CGFloat) {
        guard parameterIsEnabled else { return }
        if effectiveTool == .conceal { effectStrength = min(80, max(2, value.rounded())) }
        else { lineWidth = min(32, max(1, value.rounded())) }
    }
    func adjustParameter(by steps: CGFloat) { setParameter(parameterValue + steps) }
    override func scrollWheel(with event: NSEvent) {
        guard !isSelectingOCR, !isPickingColor, parameterIsEnabled, activeTextInput == nil else { return }
        let steps = parameterScroll.consume(event)
        if steps != 0 { adjustParameter(by: CGFloat(steps)) }
    }
    var imageRect: NSRect {
        let available = bounds.insetBy(dx: contentInset, dy: contentInset)
        let scale = min(available.width / document.base.size.width, available.height / document.base.size.height)
        let size = NSSize(width: document.base.size.width * scale, height: document.base.size.height * scale)
        return NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
    }
    private var scale: CGFloat { max(0.001, imageRect.width / document.base.size.width) }
    private func imagePoint(at local: NSPoint) -> NSPoint {
        let rect = imageRect
        return NSPoint(x: min(document.base.size.width, max(0, (local.x - rect.minX) / scale)),
                       y: min(document.base.size.height, max(0, (local.y - rect.minY) / scale)))
    }
    private func point(_ event: NSEvent) -> NSPoint {
        imagePoint(at: convert(event.locationInWindow, from: nil))
    }
    private func sampleColor(at imagePoint: NSPoint) -> (hex: String, patch: [PixelSample])? {
        guard let snapshot = pickSnapshot, let bitmap = pickBitmap,
              let index = Imaging.pixelIndex(in: snapshot, bitmap: bitmap, at: imagePoint) else { return nil }
        let radius = 6
        var patch: [PixelSample] = []
        patch.reserveCapacity((radius * 2 + 1) * (radius * 2 + 1))
        for deltaRow in -radius...radius {
            for deltaX in -radius...radius {
                guard let sample = Imaging.sample(bitmap, x: index.x + deltaX, row: index.row + deltaRow) else { return nil }
                patch.append(sample)
            }
        }
        guard patch.count == 169 else { return nil }
        return (patch[radius * 13 + radius].hex, patch)
    }
    private func clearColorHover() {
        guard hoverLocal != nil || hoverHex != nil || !hoverPatch.isEmpty else { return }
        hoverLocal = nil; hoverHex = nil; hoverPatch = []
        needsDisplay = true
    }
    private func updateColorHover(at local: NSPoint) {
        guard isPickingColor else { return }
        guard imageRect.contains(local), let sampled = sampleColor(at: imagePoint(at: local)) else {
            clearColorHover(); return
        }
        hoverLocal = local; hoverHex = sampled.hex; hoverPatch = sampled.patch
        needsDisplay = true
    }
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        updateColorHover(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        updateColorHover(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if isPickingColor { clearColorHover() }
    }
    private func selectionGeometry(_ object: AnnotationObject) -> CaptureSelection {
        var geometry = CaptureSelection(bounds: NSRect(origin: .zero, size: document.base.size))
        let b = object.bounds
        geometry.rect = NSRect(x: b.minX, y: b.minY, width: max(2, b.width), height: max(2, b.height))
        return geometry
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedWhite: 0.12, alpha: 1).setFill(); bounds.fill()
        image.draw(in: imageRect, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.saveGraphicsState()
        let transform = NSAffineTransform()
        transform.translateX(by: imageRect.minX, yBy: imageRect.minY); transform.scale(by: scale); transform.concat()
        if isSelectingOCR && points.count > 1 {
            NSColor.systemYellow.setStroke()
            let path = NSBezierPath(rect: dragRect); path.lineWidth = 2 / scale
            path.setLineDash([6 / scale, 4 / scale], count: 2, phase: 0); path.stroke()
        } else if points.count > 1 {
            let draft = makeObject(points)
            if tool == .crop || (tool == .conceal && concealStyle != .blackbox) {
                NSColor.systemCyan.setStroke()
                let path = NSBezierPath(rect: draft.bounds); path.lineWidth = 1 / scale
                path.setLineDash([6 / scale, 4 / scale], count: 2, phase: 0); path.stroke()
            } else { draft.draw() }
        }
        if let object = selectedAnnotation, activeTextInput == nil {
            let geometry = selectionGeometry(object)
            NSColor.systemCyan.setStroke()
            let outline = NSBezierPath(rect: geometry.rect); outline.lineWidth = 1 / scale; outline.stroke()
            for handle in CaptureSelection.Handle.allCases {
                let p = geometry.point(for: handle), size = 7 / scale
                let r = NSRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size)
                NSColor.white.setFill(); r.fill(); NSColor.systemCyan.setStroke(); NSBezierPath(rect: r).stroke()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        if isPickingColor { drawColorLoupe() }
    }
    private func drawColorLoupe() {
        guard isPickingColor, let hover = hoverLocal, let hex = hoverHex, hoverPatch.count == 169 else { return }
        let cell: CGFloat = 10
        let radius = 6
        let gridSize = cell * CGFloat(radius * 2 + 1)
        let padding: CGFloat = 8
        let gap: CGFloat = 6
        let footerHeight: CGFloat = 22
        let offset: CGFloat = 16
        let panelSize = NSSize(width: gridSize + padding * 2, height: padding * 2 + gridSize + gap + footerHeight)
        var origin = NSPoint(x: hover.x + offset, y: hover.y - offset - panelSize.height)
        if origin.x + panelSize.width > bounds.maxX { origin.x = hover.x - offset - panelSize.width }
        if origin.y < bounds.minY { origin.y = hover.y + offset }
        let safe = bounds.width > panelSize.width + 8 && bounds.height > panelSize.height + 8 ? bounds.insetBy(dx: 4, dy: 4) : bounds
        origin.x = min(max(safe.minX, origin.x), max(safe.minX, safe.maxX - panelSize.width))
        origin.y = min(max(safe.minY, origin.y), max(safe.minY, safe.maxY - panelSize.height))
        let panel = NSRect(origin: origin, size: panelSize)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
        shadow.shadowBlurRadius = 10
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.set()
        let panelPath = NSBezierPath(roundedRect: panel, xRadius: 8, yRadius: 8)
        NSColor(calibratedWhite: 0.07, alpha: 0.92).setFill()
        panelPath.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.35).setStroke()
        let border = NSBezierPath(roundedRect: panel.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        border.lineWidth = 1
        border.stroke()

        let grid = NSRect(x: panel.minX + padding, y: panel.minY + padding + footerHeight + gap, width: gridSize, height: gridSize)
        for row in 0..<(radius * 2 + 1) {
            let y = grid.maxY - CGFloat(row + 1) * cell
            for column in 0..<(radius * 2 + 1) {
                let sample = hoverPatch[row * (radius * 2 + 1) + column]
                NSColor(srgbRed: CGFloat(sample.red) / 255, green: CGFloat(sample.green) / 255,
                        blue: CGFloat(sample.blue) / 255, alpha: 1).setFill()
                NSRect(x: grid.minX + CGFloat(column) * cell, y: y, width: cell, height: cell).fill()
            }
        }
        let centerCell = NSRect(x: grid.minX + CGFloat(radius) * cell, y: grid.maxY - CGFloat(radius + 1) * cell, width: cell, height: cell)
        NSColor.black.withAlphaComponent(0.85).setStroke()
        let outer = NSBezierPath(rect: centerCell.insetBy(dx: -0.5, dy: -0.5)); outer.lineWidth = 3; outer.stroke()
        NSColor.white.setStroke()
        let inner = NSBezierPath(rect: centerCell.insetBy(dx: 0.5, dy: 0.5)); inner.lineWidth = 1.5; inner.stroke()

        let swatchSide: CGFloat = 18
        let footerY = panel.minY + padding + (footerHeight - swatchSide) / 2
        let swatch = NSRect(x: grid.minX, y: footerY, width: swatchSide, height: swatchSide)
        if let color = Imaging.parseColor(hex) { color.setFill(); swatch.fill() }
        NSColor.white.withAlphaComponent(0.55).setStroke()
        let swatchBorder = NSBezierPath(rect: swatch.insetBy(dx: 0.5, dy: 0.5)); swatchBorder.lineWidth = 1; swatchBorder.stroke()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let textSize = (hex as NSString).size(withAttributes: attributes)
        (hex as NSString).draw(at: NSPoint(x: swatch.maxX + 7, y: swatch.midY - textSize.height / 2), withAttributes: attributes)
    }
    private func makeObject(_ points: [NSPoint], text: String = "") -> AnnotationObject {
        AnnotationObject(tool: tool, points: points, color: AnnotationColor(color), lineWidth: lineWidth,
                         strength: effectStrength, concealStyle: concealStyle, text: text)
    }
    private var dragRect: NSRect {
        guard let first = points.first, let last = points.last else { return .zero }
        return NSRect(x: min(first.x, last.x), y: min(first.y, last.y), width: abs(last.x - first.x), height: abs(last.y - first.y))
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let local = convert(event.locationInWindow, from: nil)
        guard imageRect.contains(local), acceptsDrawingAt?(local) != false else { return }
        if isPickingColor {
            guard let hex = sampleColor(at: imagePoint(at: local))?.hex else { return }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(hex, forType: .string)
            onPickColor?(hex)
            return
        }
        flushText()
        let p = point(event)
        if isSelectingOCR {
            guard ocrLimit.contains(p) else { return }
            points = [p]; needsDisplay = true; return
        }
        if !event.modifierFlags.contains(.option) {
            // The freshly drawn object can be adjusted without changing the drawing tool.
            if let object = selectedAnnotation {
                if let handle = selectionGeometry(object).handle(at: p, tolerance: 8 / scale) {
                    startObjectDrag(object, at: p, handle: handle); return
                }
                if object.contains(p, tolerance: 6 / scale) {
                    if [.text, .number].contains(object.tool) && event.clickCount >= 2 {
                        beginText(at: object.bounds.origin, editing: object)
                    } else { startObjectDrag(object, at: p, handle: nil) }
                    return
                }
            }
            if tool == .select || ([DrawingTool.text, .number].contains(tool) && event.clickCount >= 2),
               let object = document.objects.reversed().first(where: { $0.contains(p, tolerance: 6 / scale) }) {
                selectAnnotation(object.id)
                if [.text,.number].contains(object.tool) && event.clickCount >= 2 { beginText(at: object.bounds.origin, editing: object) }
                else { startObjectDrag(object, at: p, handle: nil) }
                return
            }
        }
        selectAnnotation(nil)
        if tool == .select { return }
        if tool == .number { addNumber(at: p); return }
        if tool == .text { beginText(at: p, editing: nil) }
        else { points = [p]; needsDisplay = true }
    }
    private func startObjectDrag(_ object: AnnotationObject, at point: NSPoint, handle: CaptureSelection.Handle?) {
        draggingObject = object; dragStart = point; resizeHandle = handle; dragSnapshot = (document, selectedID)
        if let index = document.objects.firstIndex(where: { $0.id == object.id }) { beginDragRendering(objectAt: index) }
    }
    override func mouseDragged(with event: NSEvent) {
        guard !isPickingColor else { return }
        let p = point(event)
        if isSelectingOCR, let first = points.first {
            let bounded = NSPoint(x: min(ocrLimit.maxX, max(ocrLimit.minX, p.x)), y: min(ocrLimit.maxY, max(ocrLimit.minY, p.y)))
            points = [first, bounded]; needsDisplay = true; return
        }
        if var object = draggingObject, let index = document.objects.firstIndex(where: { $0.id == object.id }) {
            if let handle = resizeHandle {
                let original = selectionGeometry(object)
                if [.line, .arrow].contains(object.tool), object.points.count == 2 {
                    let h = original.point(for: handle), a = object.points[0], b = object.points[1]
                    let index = hypot(h.x - a.x, h.y - a.y) <= hypot(h.x - b.x, h.y - b.y) ? 0 : 1
                    object.points[index] = p
                } else {
                    var geometry = original
                    geometry.begin(at: geometry.point(for: handle)); geometry.update(to: p)
                    object.resize(to: geometry.rect)
                }
            } else { object.move(dx: p.x - dragStart.x, dy: p.y - dragStart.y) }
            document.objects[index] = object; invalidate(); return
        }
        guard !points.isEmpty else { return }
        if tool == .pencil || tool == .marker { points.append(p) }
        else { points = [points[0], p] }
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        guard !isPickingColor else { return }
        if isSelectingOCR {
            if points.count > 1 { _ = completeOCRSelection(dragRect) }
            return
        }
        if let snapshot = dragSnapshot {
            if snapshot.0.objects != document.objects { previous.append(snapshot); future = [] }
            draggingObject = nil; dragSnapshot = nil; resizeHandle = nil; dragPrefix = nil; refreshParameters(); return
        }
        guard points.count > 1 else { points = []; return }
        let object = makeObject(points); points = []
        if tool == .crop {
            checkpoint(); document = document.cropped(to: object.bounds); selectedID = nil; invalidate()
        } else { addAnnotation(object) }
    }
    func beginText(at position: NSPoint, editing object: AnnotationObject? = nil) {
        flushText()
        textPosition = position; textEditingID = object?.id
        let field = NSTextField(string: object?.text ?? "")
        field.font = .systemFont(ofSize: 16)
        field.placeholderString = L("텍스트 입력 후 Enter")
        field.delegate = self; field.setAccessibilityLabel(L("주석 텍스트"))
        activeTextInput = field
        guard let window else { return }
        let panel = AnnotationTextPanel(field: field)
        panel.onApply = { [weak self] in self?.flushText() }
        panel.onCancel = { [weak self] in _ = self?.cancelInteraction() }
        panel.level = NSWindow.Level(rawValue: window.level.rawValue + 1)
        let location = window.convertPoint(toScreen: convert(NSPoint(x: imageRect.minX + position.x * scale, y: imageRect.minY + position.y * scale), to: nil))
        guard let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: min(visible.maxX - panel.frame.width, max(visible.minX, location.x)),
                                     y: min(visible.maxY - panel.frame.height, max(visible.minY, location.y - panel.frame.height))))
        textPanel = panel; window.addChildWindow(panel, ordered: .above)
        NSApp.activate(ignoringOtherApps: true); panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field); field.selectText(nil)
    }
    private func dismissTextPanel() {
        guard let panel = textPanel else { return }
        textPanel = nil; panel.onCancel = nil
        panel.parent?.removeChildWindow(panel); panel.close()
        window?.makeKeyAndOrderFront(nil); window?.makeFirstResponder(self)
    }
    func flushText() {
        guard let field = activeTextInput else { return }
        let text = field.stringValue, editingID = textEditingID
        field.delegate = nil; activeTextInput = nil; textEditingID = nil; field.removeFromSuperview()
        dismissTextPanel()
        if let editingID, let index = document.objects.firstIndex(where: { $0.id == editingID }) {
            guard document.objects[index].text != text else { return }
            checkpoint()
            if text.isEmpty { document.objects.remove(at: index); selectedID = nil }
            else { document.objects[index].text = text }
            invalidate()
        } else if !text.isEmpty {
            var object = makeObject([textPosition], text: text); object.tool = .text; addAnnotation(object)
        }
    }
    // Commit explicitly with Enter/확인 or when the user changes tools. A temporary
    // field-editor focus transition must not silently remove an empty input field.
    func controlTextDidEndEditing(_ notification: Notification) {}
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) { flushText(); window?.makeFirstResponder(self); return true }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) { _ = cancelInteraction(); window?.makeFirstResponder(self); return true }
        return false
    }
    @discardableResult func cancelInteraction() -> Bool {
        if isPickingColor { cancelColorPick(); return true }
        if isSelectingOCR { cancelOCRSelection(); return true }
        if let field = activeTextInput {
            field.delegate = nil; activeTextInput = nil; textEditingID = nil; field.removeFromSuperview()
            dismissTextPanel(); refreshParameters(); return true
        }
        if selectedAnnotation != nil { selectAnnotation(nil); return true }
        return false
    }
    func handleSelectionKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, activeTextInput == nil else { return false }
        if isPickingColor, event.keyCode == KeyCode.escape { cancelColorPick(); return true }
        if isSelectingOCR, event.keyCode == KeyCode.escape { cancelOCRSelection(); return true }
        guard selectedAnnotation != nil else { return false }
        if event.keyCode == KeyCode.escape { return cancelInteraction() }
        if [KeyCode.deleteKey, KeyCode.forwardDelete].contains(event.keyCode) { deleteSelection(); return true }
        guard event.modifierFlags.intersection([.command,.option,.control]).isEmpty else { return false }
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case KeyCode.left: moveSelection(dx: -step, dy: 0)
        case KeyCode.right: moveSelection(dx: step, dy: 0)
        case KeyCode.down: moveSelection(dx: 0, dy: -step)
        case KeyCode.up: moveSelection(dx: 0, dy: step)
        default: return false
        }
        return true
    }
    func commit(_ output: NSImage) {
        if isPickingColor { cancelColorPick() }
        checkpoint(); document = AnnotationDocument(base: output); selectedID = nil; invalidate()
    }
    func undoEdit() {
        flushText()
        guard let last = previous.popLast() else { return }
        future.append((document, selectedID)); document = last.0; selectedID = last.1
        selectAnnotation(selectedID); invalidate()
    }
    func redoEdit() {
        guard let last = future.popLast() else { return }
        previous.append((document, selectedID)); document = last.0; selectedID = last.1
        selectAnnotation(selectedID); invalidate()
    }
    @objc func copy(_ sender: Any?) { flushText(); if let onCopy { onCopy() } else { copyImage(image) } }
    override func keyDown(with event: NSEvent) {
        if [KeyCode.returnKey, KeyCode.keypadEnter].contains(event.keyCode), !event.modifierFlags.contains(.command) { return }
        if !handleSelectionKey(event), onShortcut?(event) != true { super.keyDown(with: event) }
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool { handleSelectionKey(event) || (onShortcut?(event) ?? false) }
}

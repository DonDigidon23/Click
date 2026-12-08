import AppKit
import SwiftUI

@MainActor
final class AreaPicker {
    private var panel: SelectionPanel?
    private var hiddenWindows = [NSWindow]()
    private var completion: ((WorkArea?) -> Void)?

    func begin(_ completion: @escaping (WorkArea?) -> Void) {
        guard panel == nil, let first = NSScreen.screens.first else { return }
        self.completion = completion
        hiddenWindows = NSApp.windows.filter { $0.isVisible }
        hiddenWindows.forEach { $0.orderOut(nil) }
        let frame = NSScreen.screens.dropFirst().reduce(first.frame) { $0.union($1.frame) }
        let panel = SelectionPanel(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        panel.worksWhenModal = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        let view = SelectionView(frame: NSRect(origin: .zero, size: frame.size))
        view.finished = { [weak self] rect in self?.finish(rect) }
        panel.contentView = view
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(view)
        NSCursor.crosshair.push()
    }

    private func finish(_ rect: CGRect?) {
        let area = rect.map { rect in
            let height = CGDisplayBounds(CGMainDisplayID()).height
            return WorkArea(first: ScreenPoint(x: Int(ceil(rect.minX)), y: Int(ceil(height - rect.maxY))),
                            second: ScreenPoint(x: Int(floor(rect.maxX)), y: Int(floor(height - rect.minY))))
        }
        NSCursor.pop()
        panel?.close()
        panel = nil
        hiddenWindows.forEach { $0.orderFront(nil) }
        hiddenWindows.last?.makeKey()
        hiddenWindows = []
        let callback = completion
        completion = nil
        callback?(area?.isValid == true ? area : nil)
    }
}

private final class SelectionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private final class SelectionView: NSView {
    var finished: ((CGRect?) -> Void)?
    private var origin: NSPoint?
    private var end: NSPoint?
    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    private var selection: CGRect? {
        guard let origin, let end else { return nil }
        return CGRect(x: min(origin.x, end.x), y: min(origin.y, end.y),
                      width: abs(end.x - origin.x), height: abs(end.y - origin.y))
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.42).setFill()
        bounds.fill()
        if let selection {
            NSColor.clear.setFill()
            selection.fill(using: .copy)
            NSColor.systemMint.setStroke()
            let border = NSBezierPath(rect: selection)
            border.lineWidth = 2
            border.stroke()
        }
        let text = "Выделите рабочую область мышью · Esc — отмена"
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 18, weight: .semibold), .foregroundColor: NSColor.white]
        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.screens[0]
        let local = window!.convertFromScreen(screen.visibleFrame)
        text.draw(at: CGPoint(x: local.midX - text.size(withAttributes: attrs).width / 2, y: local.maxY - 70), withAttributes: attrs)
    }

    override func mouseDown(with event: NSEvent) {
        origin = convert(event.locationInWindow, from: nil)
        end = origin
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        end = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        end = convert(event.locationInWindow, from: nil)
        guard let selection, selection.width >= 2, selection.height >= 2, let window else { return }
        finished?(window.convertToScreen(selection))
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { finished?(nil) }
    }
}

struct AreaEditor: View {
    @ViewState private var area: WorkArea?
    private let picker = AreaPicker()
    var save: (WorkArea?) -> Void
    @Environment(\.dismiss) private var dismiss

    init(area: WorkArea?, save: @escaping (WorkArea?) -> Void) {
        _area = State(initialValue: area)
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Рабочая область").font(.title2.bold())
            Text("Выделите прямоугольник на экране. Клики, перемещения и запись будут воспроизводиться в этих границах. Выход за них остановит сценарий.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(area == nil ? "Выделить область…" : "Выделить заново…") {
                picker.begin { selected in if let selected { area = selected } }
            }.controlSize(.large)
            if let area {
                Label(area.label, systemImage: "rectangle.dashed").font(.system(.callout, design: .monospaced))
            }
            HStack {
                if area != nil {
                    Button("Убрать ограничение") { save(nil); dismiss() }
                }
                Spacer()
                Button("Отмена") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Сохранить") { save(area); dismiss() }
                    .keyboardShortcut(.defaultAction).disabled(area?.isValid != true)
            }
        }.padding(24).frame(width: 460)
    }
}

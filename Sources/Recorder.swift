import AppKit
import Carbon

@MainActor
final class Recorder {
    static let eventMarker: Int64 = 0x434C49434B
    static let mouseTypes: Set<CGEventType> = [
        .mouseMoved, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
        .otherMouseDown, .otherMouseUp, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel
    ]
    static let eventTypes = mouseTypes.union([.keyDown, .keyUp, .flagsChanged])
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var timer: Timer?
    private var started: TimeInterval = 0
    private var lastMotion = -Double.infinity
    private var pendingMotion: CapturedEvent?
    private(set) var samples = [CapturedEvent]()
    private var failure: ((String) -> Void)?
    private var generation = UUID()
    private var accepting = true
    private var serializedBytes = 0
    private var maximumSerializedBytes = 16 * 1024 * 1024
    private let secureInputEnabled: () -> Bool
    var onCount: ((Int) -> Void)?

    init(secureInputEnabled: @escaping () -> Bool = { IsSecureEventInputEnabled() }) {
        self.secureInputEnabled = secureInputEnabled
    }

    func start(maximumSerializedBytes: Int = 16 * 1024 * 1024, failure: @escaping (String) -> Void) throws {
        guard tap == nil else { return }
        guard (1...(32 * 1024 * 1024)).contains(maximumSerializedBytes) else {
            throw PlaybackError("Для новой записи недостаточно места в файле сценариев.")
        }
        guard !secureInputEnabled() else {
            throw PlaybackError("Включён защищённый ввод macOS. Закройте поле пароля и попробуйте снова.")
        }
        let mask = Self.eventTypes.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                         eventsOfInterest: mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let recorder = Unmanaged<Recorder>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    recorder.fail("Запись прервана macOS. Сохранена полученная часть.")
                } else {
                    recorder.accept(event)
                }
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            throw PlaybackError("Разрешите Click «Мониторинг ввода» в настройках macOS.")
        }
        guard let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            CFMachPortInvalidate(tap)
            throw PlaybackError("Не удалось начать запись.")
        }
        self.failure = failure
        generation = UUID()
        accepting = true
        serializedBytes = 0
        self.maximumSerializedBytes = maximumSerializedBytes
        self.tap = tap
        self.source = source
        samples = []
        pendingMotion = nil
        lastMotion = -Double.infinity
        started = ProcessInfo.processInfo.systemUptime
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.secureInputEnabled() { self.fail("Запись остановлена: macOS включила защищённый ввод.") }
                else if ProcessInfo.processInfo.systemUptime - self.started >= 3600 {
                    self.fail("Запись сохранена. Максимальная длительность одной записи — 1 час.")
                }
            }
        }
    }

    // Used by the event tap and by deterministic capture checks.
    func accept(_ event: CGEvent, elapsed: TimeInterval? = nil) {
        guard accepting else { return }
        guard !secureInputEnabled() else {
            fail("Запись остановлена: macOS включила защищённый ввод.")
            return
        }
        guard Self.eventTypes.contains(event.type),
              event.getIntegerValueField(.eventSourceUserData) != Self.eventMarker else { return }
        if [.keyDown, .keyUp, .flagsChanged].contains(event.type),
           HotKeys.isControl(code: UInt16(clamping: event.getIntegerValueField(.keyboardEventKeycode)), flags: event.flags) {
            return
        }
        do { try NativeEventValidation.validate(event) }
        catch {
            fail("Запись остановлена: получено неподдерживаемое событие ввода.")
            return
        }
        guard let data = event.data, CFDataGetLength(data) <= NativeEventValidation.maximumDataBytes else {
            fail("Запись остановлена: событие ввода превышает допустимый размер.")
            return
        }
        let time = max(samples.last?.time ?? 0, elapsed ?? (ProcessInfo.processInfo.systemUptime - started))
        let sample = CapturedEvent(time: time, data: data as Data)
        let motion = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged].contains(event.type)
        guard samples.count < 99_998 else {
            fail("Запись сохранена: достигнут предел 100 000 событий.")
            return
        }
        let pendingBytes = motion ? 0 : pendingMotion.map(Self.serializedCost) ?? 0
        guard serializedBytes + pendingBytes + Self.serializedCost(sample) <= maximumSerializedBytes else {
            fail("Запись сохранена: достигнут доступный размер файла сценариев.")
            return
        }
        if motion {
            pendingMotion = sample
            if time - lastMotion >= 1.0 / 60.0 {
                flushMotion()
                lastMotion = time
            }
        } else {
            flushMotion()
            samples.append(sample)
            serializedBytes += Self.serializedCost(sample)
        }
        if samples.count % 30 == 1 { onCount?(samples.count) }
    }

    private static func serializedCost(_ sample: CapturedEvent) -> Int {
        ((sample.data.count + 2) / 3) * 4 + 128
    }

    private func flushMotion() {
        if let pendingMotion {
            samples.append(pendingMotion)
            serializedBytes += Self.serializedCost(pendingMotion)
        }
        pendingMotion = nil
    }

    private func fail(_ message: String) {
        guard accepting else { return }
        accepting = false
        let callback = failure
        let token = generation
        failure = nil
        timer?.invalidate()
        timer = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        Task { [weak self] in
            guard let self, self.generation == token else { return }
            callback?(message)
        }
    }

    func stop(elapsed: TimeInterval? = nil) -> ActionStep? {
        generation = UUID()
        accepting = false
        timer?.invalidate()
        timer = nil
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        source = nil
        tap = nil
        failure = nil
        flushMotion()
        guard !samples.isEmpty else { return nil }
        var step = ActionStep(kind: .recording)
        step.events = samples
        step.seconds = max(samples.last?.time ?? 0, (elapsed ?? (ProcessInfo.processInfo.systemUptime - started)))
        samples = []
        serializedBytes = 0
        return step
    }
}

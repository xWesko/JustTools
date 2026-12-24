import Foundation
import IOKit.pwr_mgt

/// Impide que el Mac y la pantalla se suspendan por inactividad.
/// macOS retira el bloqueo por sí solo si la app se cierra.
@MainActor
final class KeepAwake: ObservableObject {
    @Published private(set) var isActive = false
    /// nil = sin límite de tiempo.
    @Published private(set) var endDate: Date?

    private var assertion = IOPMAssertionID(0)
    private var timer: Timer?

    @discardableResult
    func start(for duration: TimeInterval?) -> Bool {
        stop()
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertPreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "JustTools: evitar suspensión" as CFString, &assertion)
        guard result == kIOReturnSuccess else { return false }
        isActive = true
        if let duration {
            let end = Date().addingTimeInterval(duration)
            endDate = end
            let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.stop() }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
        return true
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        if isActive { IOPMAssertionRelease(assertion) }
        isActive = false
    }
}

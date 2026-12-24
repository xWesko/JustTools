import AppKit

struct FreeStep: Identifiable {
    enum State: Equatable {
        case pending, running, done
        case warning(String)
    }

    let id: Int
    let title: String
    var icon: NSImage?
    var state: State = .pending
}

/// Una liberación de memoria: sus pasos y, al terminar, la comparación antes/después.
struct FreeRun {
    var steps: [FreeStep]
    let before: MemoryInfo
    var after: MemoryInfo?

    var isFinished: Bool { after != nil }

    /// Bajada real de la RAM usada; 0 si no bajó.
    func freed(comparedTo current: MemoryInfo) -> UInt64 {
        before.used > current.used ? before.used - current.used : 0
    }

    var headline: String {
        guard let after else { return "Liberando RAM…" }
        // Por debajo de 50 MB es la variación normal del sistema, no algo liberado.
        let threshold: UInt64 = 50 * 1_048_576
        let ram = freed(comparedTo: after)
        if ram >= threshold { return "Se liberaron \(ram.compactSize) de RAM" }
        let cache = before.cached > after.cached ? before.cached - after.cached : 0
        if cache >= threshold { return "Se vaciaron \(cache.compactSize) de caché" }
        return "La RAM usada no bajó"
    }

    /// Texto corto para la barra de menús.
    var menuBarText: String {
        guard let after else { return "Liberando…" }
        let ram = freed(comparedTo: after)
        return ram >= 50 * 1_048_576 ? "✓ −\(ram.compactSize)" : "✓ Listo"
    }
}

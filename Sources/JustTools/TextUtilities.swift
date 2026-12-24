import Foundation

/// Conversiones de «Utilidades». Todo ocurre en el Mac: nada se envía a internet.
enum TextUtilities {
    struct Failure: Error, Equatable { let message: String }

    // MARK: - JSON

    /// Cambia solo los espacios: conserva el orden de las claves y los números tal como están escritos.
    static func json(_ text: String, minified: Bool) -> Result<String, Failure> {
        do {
            _ = try JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)
        } catch {
            guard let index = (error as NSError).userInfo["NSJSONSerializationErrorIndex"] as? Int else {
                return .failure(Failure(message: "No es un JSON válido."))
            }
            let before = String(decoding: Data(text.utf8).prefix(index), as: UTF8.self)
            let lines = before.split(separator: "\n", omittingEmptySubsequences: false)
            return .failure(Failure(message: "JSON no válido cerca de la línea \(lines.count), columna \((lines.last?.count ?? 0) + 1)."))
        }
        var output = "", depth = 0, inString = false, isEscaped = false
        let characters = Array(text.unicodeScalars)
        func newLine() { if !minified { output += "\n" + String(repeating: "  ", count: depth) } }
        func isSpace(_ scalar: Unicode.Scalar) -> Bool { [" ", "\n", "\r", "\t"].contains(scalar) }
        var index = 0
        while index < characters.count {
            let scalar = characters[index]
            index += 1
            if inString {
                output.unicodeScalars.append(scalar)
                if isEscaped { isEscaped = false } else if scalar == "\\" { isEscaped = true } else if scalar == "\"" { inString = false }
                continue
            }
            switch scalar {
            case "{", "[":
                output.unicodeScalars.append(scalar)
                var next = index
                while next < characters.count, isSpace(characters[next]) { next += 1 }
                if next < characters.count, characters[next] == "}" || characters[next] == "]" {
                    output.unicodeScalars.append(characters[next])
                    index = next + 1
                } else {
                    depth += 1
                    newLine()
                }
            case "}", "]":
                depth -= 1
                newLine()
                output.unicodeScalars.append(scalar)
            case ",":
                output += ","
                newLine()
            case ":":
                output += minified ? ":" : ": "
            case _ where isSpace(scalar), "\u{FEFF}":
                break
            default:
                output.unicodeScalars.append(scalar)
                if scalar == "\"" { inString = true }
            }
        }
        return .success(output)
    }

    // MARK: - Base64 y JWT

    /// Acepta también la variante para URL y los saltos de línea.
    static func decodeBase64(_ text: String) -> Data? {
        var clean = text.filter { !$0.isWhitespace }.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while clean.hasSuffix("=") { clean.removeLast() }
        guard clean.count % 4 != 1 else { return nil }
        return Data(base64Encoded: clean + String(repeating: "=", count: (4 - clean.count % 4) % 4))
    }

    static func base64Text(_ text: String) -> Result<String, Failure> {
        guard let data = decodeBase64(text) else { return .failure(Failure(message: "No es Base64 válido.")) }
        guard let result = String(data: data, encoding: .utf8) else {
            return .failure(Failure(message: "Contiene \(data.count) bytes que no son texto."))
        }
        return .success(result)
    }

    struct Token: Equatable {
        var header: String
        var payload: String
        var issued: Date?
        var expires: Date?
    }

    static func jwt(_ text: String) -> Result<Token, Failure> {
        var clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.lowercased().hasPrefix("bearer ") { clean = String(clean.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
        let parts = clean.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, let header = section(parts[0]), let payload = section(parts[1]) else {
            return .failure(Failure(message: "No es un JWT: debe tener tres partes separadas por puntos."))
        }
        func date(_ key: String) -> Date? { (payload.values[key] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) } }
        return .success(Token(header: header.text, payload: payload.text, issued: date("iat"), expires: date("exp")))
    }

    private static func section(_ part: String) -> (text: String, values: [String: Any])? {
        guard let data = decodeBase64(part), let text = String(data: data, encoding: .utf8),
              let values = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              case .success(let formatted) = json(text, minified: false) else { return nil }
        return (formatted, values)
    }

    // MARK: - Fechas

    /// Acepta segundos, milisegundos, ISO 8601 o «2026-12-24 10:30» en hora local.
    static func date(_ text: String) -> Date? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let number = Double(clean), number.isFinite {
            let seconds = abs(number) >= 100_000_000_000 ? number / 1000 : number
            return abs(seconds) < 100_000_000_000 ? Date(timeIntervalSince1970: seconds) : nil
        }
        let iso = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds]] {
            iso.formatOptions = options
            if let date = iso.date(from: clean) { return date }
        }
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            local.dateFormat = format
            if let date = local.date(from: clean) { return date }
        }
        return nil
    }

    static func dateRows(_ date: Date, zone: TimeZone = .current) -> [(title: String, value: String)] {
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.timeZone = zone
        local.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return [("Hora local", local.string(from: date)), ("ISO 8601 (UTC)", ISO8601DateFormatter().string(from: date)),
                ("Segundos", "\(Int(date.timeIntervalSince1970.rounded(.down)))"),
                ("Milisegundos", "\(Int((date.timeIntervalSince1970 * 1000).rounded()))")]
    }
}

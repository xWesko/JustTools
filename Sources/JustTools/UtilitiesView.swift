import SwiftUI

struct UtilitiesView: View {
    enum Mode: String, CaseIterable {
        case json = "JSON", jwt = "JWT", base64 = "Base64", uuid = "UUID", date = "Fecha"
    }

    @State private var mode = Mode.json
    @State private var input: [Mode: String]
    @State private var isMinified = false
    @State private var decodes = false
    @State private var uuids = Self.makeUUIDs()

    init(sample: Bool = false) {
        _input = State(initialValue: sample ? [.json: #"{"id":42,"nombre":"Tienda","precio":19.90,"activo":true}"#] : [:])
    }

    private var text: String { input[mode] ?? "" }
    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Utilidad", selection: $mode) { ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) } }
                .pickerStyle(.segmented).labelsHidden()
            switch mode {
            case .json:
                editor("Pega un JSON")
                option("Formato", "Con sangría", "En una línea", $isMinified)
                if !isEmpty { result(TextUtilities.json(text, minified: isMinified)) }
            case .jwt:
                editor("Pega un token")
                if !isEmpty { token }
            case .base64:
                editor(decodes ? "Pega el Base64" : "Escribe un texto")
                option("Acción", "Codificar", "Decodificar", $decodes)
                if !isEmpty { result(decodes ? TextUtilities.base64Text(text) : .success(Data(text.utf8).base64EncodedString())) }
            case .uuid:
                ForEach(Array(uuids.enumerated()), id: \.element) { index, uuid in CopyRow(title: "\(index + 1)", value: uuid) }
                Button("Generar otros") { uuids = Self.makeUUIDs() }
            case .date: dates
            }
            Text("Todo se procesa en tu Mac.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private static func makeUUIDs() -> [String] { (0..<5).map { _ in UUID().uuidString.lowercased() } }

    private var binding: Binding<String> { Binding(get: { input[mode] ?? "" }, set: { input[mode] = $0 }) }

    private func editor(_ placeholder: String) -> some View {
        TextEditor(text: binding)
            .font(.system(.callout, design: .monospaced))
            .scrollContentBackground(.hidden)
            .padding(6)
            .frame(height: 90)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .topLeading) {
                if text.isEmpty { Text(placeholder).font(.callout).foregroundStyle(.secondary).padding(.leading, 11).padding(.top, 6).allowsHitTesting(false) }
            }
            .overlay(alignment: .bottomTrailing) {
                HStack {
                    if text.isEmpty {
                        Button("Pegar") { input[mode] = NSPasteboard.general.string(forType: .string) ?? "" }
                    } else {
                        Button("Borrar") { input[mode] = "" }
                    }
                }
                .controlSize(.small).padding(6)
            }
            .accessibilityLabel(placeholder)
    }

    private func option(_ title: String, _ first: String, _ second: String, _ value: Binding<Bool>) -> some View {
        Picker(title, selection: value) {
            Text(first).tag(false)
            Text(second).tag(true)
        }
        .pickerStyle(.radioGroup).horizontalRadioGroupLayout().labelsHidden().font(.callout)
    }

    @ViewBuilder
    private func result(_ result: Result<String, TextUtilities.Failure>, title: String = "Resultado", height: CGFloat = 190) -> some View {
        switch result {
        case .success(let value):
            HStack {
                Text(title).font(.callout).fontWeight(.semibold)
                Spacer()
                CopyButton(value: value, title: title)
            }
            ScrollView {
                // Un texto enorme congelaría la vista; «Copiar» siempre lleva todo.
                Text(value.prefix(20_000)).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading).padding(8)
            }
            .frame(height: min(height, CGFloat(value.prefix(4000).split(separator: "\n", omittingEmptySubsequences: false)
                .reduce(0) { $0 + 1 + $1.count / 40 }) * 16 + 18))
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            if value.count > 20_000 { Text("Se muestra solo el principio.").font(.caption).foregroundStyle(.secondary) }
        case .failure(let failure): problem(failure.message)
        }
    }

    private func problem(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var token: some View {
        switch TextUtilities.jwt(text) {
        case .failure(let failure): problem(failure.message)
        case .success(let token):
            result(.success(token.payload), title: "Datos")
            result(.success(token.header), title: "Encabezado", height: 80)
            VStack(alignment: .leading, spacing: 2) {
                if let issued = token.issued { Text("Emitido: \(issued.formatted(date: .abbreviated, time: .shortened))") }
                if let expires = token.expires {
                    Text("\(expires < Date() ? "Venció" : "Vence"): \(expires.formatted(date: .abbreviated, time: .shortened))")
                        .foregroundStyle(expires < Date() ? .red : .green)
                }
                Text("No se comprueba la firma.").foregroundStyle(.secondary)
            }
            .font(.caption)
        }
    }

    @ViewBuilder
    private var dates: some View {
        HStack {
            TextField("1766577600 o 2026-12-24 10:30", text: binding).textFieldStyle(.roundedBorder)
            Button("Ahora") { input[.date] = "\(Int(Date().timeIntervalSince1970))" }
        }
        if !isEmpty {
            if let date = TextUtilities.date(text) {
                VStack(spacing: 2) { ForEach(TextUtilities.dateRows(date), id: \.title) { CopyRow(title: $0.title, value: $0.value) } }
            } else {
                problem("No reconozco esa fecha.")
            }
        }
    }
}

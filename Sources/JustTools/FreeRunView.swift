import SwiftUI

struct FreeRunView: View {
    let run: FreeRun
    let current: MemoryInfo
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let result = run.result {
                ResultBadge(title: "Listo", amount: result.amount, caption: result.caption, isSuccess: result.amount != nil)
                    .frame(maxWidth: .infinity)
            } else {
                Text("Liberando RAM…").font(.headline)
            }
            VStack(alignment: .leading, spacing: 7) {
                ForEach(run.steps) { stepRow($0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            if let after = run.after {
                Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 5) {
                    GridRow {
                        Text("")
                        Text("Antes")
                        Text("Después")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    comparison("RAM usada", run.before.used, after.used)
                    comparison("Caché", run.before.cached, after.cached)
                    comparison("Libre", run.before.free, after.free)
                }
                HStack {
                    Spacer()
                    Button("Listo", action: onClose).buttonStyle(.borderedProminent)
                }
            } else {
                HStack {
                    Text("Liberado hasta ahora").foregroundStyle(.secondary)
                    Spacer()
                    Text(run.freed(comparedTo: current).compactSize).monospacedDigit()
                }
            }
        }
        .font(.callout)
    }

    private func comparison(_ title: String, _ before: UInt64, _ after: UInt64) -> some View {
        GridRow {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            Text(before.compactSize).foregroundStyle(.secondary)
            Text(after.compactSize).fontWeight(.semibold)
        }
        .monospacedDigit()
    }

    private func stepRow(_ step: FreeStep) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Group {
                switch step.state {
                case .pending: Image(systemName: "circle").foregroundStyle(.tertiary)
                case .running: ProgressView().controlSize(.small)
                case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                case .warning: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            .frame(width: 18, height: 18)
            if let icon = step.icon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
            VStack(alignment: .leading, spacing: 1) {
                Text(step.title).lineLimit(1).truncationMode(.middle)
                if case .warning(let reason) = step.state {
                    Text(reason).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

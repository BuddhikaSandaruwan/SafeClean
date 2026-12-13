import SwiftUI
import AppKit
import SafeCleanCore

extension RiskLevel {
    var color: Color {
        switch self {
        case .safe: return .green
        case .caution: return .orange
        case .review: return .red
        }
    }

    var symbol: String {
        switch self {
        case .safe: return "checkmark.shield.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .review: return "eye.fill"
        }
    }
}

extension View {
    func cardStyle(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
    }
}

struct RiskBadge: View {
    let risk: RiskLevel

    var body: some View {
        Label(risk.title, systemImage: risk.symbol)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(risk.color.opacity(0.15), in: Capsule())
            .foregroundStyle(risk.color)
            .help(risk.explanation)
    }
}

struct Banner: View {
    let symbol: String
    let text: String
    var tint: Color = .orange
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 18)
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(tint.opacity(0.25)))
    }
}

struct InfoCard: View {
    let title: String
    let symbol: String
    let text: String
    var footnote: String? = nil
    var tint: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            if let footnote {
                Text(footnote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .cardStyle(padding: 14)
    }
}

struct DiskUsageBar: View {
    let disk: DiskInfo
    let selected: Int64

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label(disk.name, systemImage: "internaldrive.fill")
                    .font(.headline)
                Spacer()
                Text("\(disk.available.byteString) free of \(disk.total.byteString)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            GeometryReader { geo in
                let total = CGFloat(max(disk.total, 1))
                let usedWidth = geo.size.width * CGFloat(disk.used) / total
                let selectedWidth = min(geo.size.width * CGFloat(selected) / total, usedWidth)
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.primary.opacity(0.08))
                    Rectangle().fill(Color.accentColor.gradient).frame(width: usedWidth)
                    Rectangle().fill(Color.green.gradient)
                        .frame(width: selectedWidth)
                        .offset(x: usedWidth - selectedWidth)
                }
                .clipShape(Capsule())
            }
            .frame(height: 14)
            HStack(spacing: 16) {
                legendDot(Color.accentColor, "Used \(disk.used.byteString)")
                if selected > 0 {
                    legendDot(.green, "Selected to clean \(selected.byteString)")
                    Spacer()
                    Text("Free space after cleaning: about \((disk.available + selected).byteString)")
                        .font(.caption.weight(.medium))
                } else {
                    legendDot(Color.primary.opacity(0.15), "Free \(disk.available.byteString)")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func legendDot(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).monospacedDigit()
        }
    }
}

struct ItemIcon: View {
    let item: CleanupItem
    var size: CGFloat = 28

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: (item.ownerAppURL ?? item.url).path))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

extension ContentKind {
    var color: Color {
        switch self {
        case .webContent: return .blue
        case .compiledCode: return .purple
        case .graphics: return .pink
        case .media: return .red
        case .images: return .orange
        case .updates: return .teal
        case .packages: return .brown
        case .indexes: return .indigo
        case .logs: return .gray
        case .temporary: return .yellow
        case .fonts: return .mint
        case .other: return Color(white: 0.55)
        }
    }
}

/// "Can you get it back?" in plain words, for a category and removal mode.
func recoverabilityText(for definition: CategoryDefinition, mode: DeleteMode) -> String {
    if definition.permanentOnly { return "No. It is already in the Trash and will be erased." }
    if definition.requiresAdmin {
        return definition.recoverability == .regenerates
            ? "Yes, macOS re-creates it when needed. System files are erased directly, not moved to the Trash."
            : "No. System files are erased directly, not moved to the Trash."
    }
    let fromTrash = mode == .moveToTrash ? " Until you empty the Trash you can also use \u{201C}Put Back\u{201D}." : ""
    switch definition.recoverability {
    case .regenerates: return "Yes, it is re-created automatically." + fromTrash
    case .redownloads: return "Yes, it is downloaded again when needed." + fromTrash
    case .permanent:
        return mode == .moveToTrash
            ? "Only from the Trash, until you empty it. After that, only from a backup."
            : "No. Only from a backup, if you have one."
    }
}

/// Small coloured labels showing what's inside an item.
struct ContentChips: View {
    let parts: [ContentPart]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(parts.prefix(3)) { part in
                Label("\(part.kind.shortTitle) \(part.size.byteString)", systemImage: part.kind.symbol)
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(part.kind.color.opacity(0.15), in: Capsule())
                    .foregroundStyle(part.kind.color)
                    .help(part.kind.impact)
            }
        }
    }
}

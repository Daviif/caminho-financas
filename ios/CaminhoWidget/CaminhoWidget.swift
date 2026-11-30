import SwiftUI
import WidgetKit

// Chaves gravadas pelo app Flutter via home_widget (lib/core/widget_sync.dart).
private let appGroup = "group.br.app.caminho"

struct Entry: TimelineEntry {
    let date: Date
    let balance: String?     // nil quando o App Group não está disponível
    let monthSpend: String?
    let monthLabel: String?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), balance: "R$ 0,00", monthSpend: "R$ 0,00", monthLabel: "este mês")
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(load())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        // O app pede o recarregamento a cada mudança; a hora é só uma rede de segurança.
        completion(Timeline(entries: [load()], policy: .after(Date().addingTimeInterval(3600))))
    }

    private func load() -> Entry {
        let d = UserDefaults(suiteName: appGroup)
        return Entry(
            date: Date(),
            balance: d?.string(forKey: "balance"),
            monthSpend: d?.string(forKey: "monthSpend"),
            monthLabel: d?.string(forKey: "monthLabel")
        )
    }
}

private let amber = Color(red: 0.949, green: 0.722, blue: 0.294)
private let ink = Color(red: 0.165, green: 0.114, blue: 0.008)
private let bg = Color(red: 0.071, green: 0.082, blue: 0.110)
private let muted = Color(red: 0.557, green: 0.600, blue: 0.678)
private let addURL = URL(string: "caminho://app/add")!

struct AddButton: View {
    var body: some View {
        Link(destination: addURL) {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                Text("Lançar").fontWeight(.bold)
            }
            .font(.system(size: 14))
            .foregroundColor(ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(amber)
            .clipShape(Capsule())
        }
    }
}

struct WidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let balance = entry.balance {
                Text("Saldo em conta").font(.system(size: 12)).foregroundColor(muted)
                Text(balance)
                    .font(.system(size: family == .systemSmall ? 22 : 28, weight: .bold))
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                if family != .systemSmall, let spend = entry.monthSpend {
                    Text("Gasto em \(entry.monthLabel ?? "este mês"): \(spend)")
                        .font(.system(size: 12)).foregroundColor(muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                AddButton()
            } else {
                // Sem dados compartilhados: o widget vira um atalho para lançar.
                Text("Caminho").font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                Text("Toque para lançar um gasto").font(.system(size: 12)).foregroundColor(muted)
                Spacer(minLength: 0)
                AddButton()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(14)
        .widgetBackgroundCompat(bg)
        .widgetURL(URL(string: "caminho://app/")!)
    }
}

extension View {
    @ViewBuilder
    func widgetBackgroundCompat(_ color: Color) -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(color, for: .widget)
        } else {
            self.background(color)
        }
    }
}

struct CaminhoWidget: Widget {
    let kind = "CaminhoWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            WidgetView(entry: entry)
        }
        .configurationDisplayName("Caminho")
        .description("Saldo e atalho para lançar um gasto.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct CaminhoWidgetBundle: WidgetBundle {
    var body: some Widget { CaminhoWidget() }
}

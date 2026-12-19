import SwiftUI
import WidgetKit

/// A Home Screen and Lock Screen widget that shows the chosen talk voice and a
/// Talk button. Tapping it opens Stardive and starts a Talk Mode session right away.
struct TalkModeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StardiveTalkMode", provider: TalkModeProvider()) { entry in
            TalkWidgetView(entry: entry)
        }
        .configurationDisplayName("Talk Mode")
        .description("Start talking with Stardive from the Home Screen or Lock Screen.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct TalkWidgetEntry: TimelineEntry {
    let date: Date
    let voiceName: String
}

struct TalkModeProvider: TimelineProvider {
    func placeholder(in context: Context) -> TalkWidgetEntry {
        TalkWidgetEntry(date: Date(), voiceName: "Automatic")
    }

    func getSnapshot(in context: Context, completion: @escaping (TalkWidgetEntry) -> Void) {
        completion(TalkWidgetEntry(date: Date(), voiceName: TalkWidgetStore.voiceName()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TalkWidgetEntry>) -> Void) {
        let entry = TalkWidgetEntry(date: Date(), voiceName: TalkWidgetStore.voiceName())
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(60 * 60))))
    }
}

struct TalkWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TalkWidgetEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                TalkLockWidget(entry: entry)
            case .systemMedium:
                TalkMediumWidget(entry: entry)
            default:
                TalkSmallWidget(entry: entry)
            }
        }
        .containerBackground(for: .widget) {
            if family == .accessoryRectangular {
                Color.clear
            } else {
                Color.black
            }
        }
        .widgetURL(TalkWidgetStore.talkURL)
    }
}

private struct TalkSmallWidget: View {
    let entry: TalkWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "waveform")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.cyan)
                Spacer()
                Text("Stardive")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text("Talk Mode")
                .font(.headline)
                .foregroundStyle(.white)
            Text(entry.voiceName)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Link(destination: TalkWidgetStore.talkURL) {
                Label("Talk", systemImage: "mic.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .foregroundStyle(.black)
                    .background(.cyan, in: Capsule())
            }
        }
    }
}

private struct TalkMediumWidget: View {
    let entry: TalkWidgetEntry

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(.cyan.opacity(0.22))
                    .frame(width: 72, height: 72)
                Image(systemName: "waveform")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.cyan)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Talk Mode")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text(entry.voiceName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("Tap to start talking")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            Link(destination: TalkWidgetStore.talkURL) {
                Label("Talk", systemImage: "mic.fill")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .foregroundStyle(.black)
                    .background(.cyan, in: Capsule())
            }
        }
    }
}

private struct TalkLockWidget: View {
    let entry: TalkWidgetEntry

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform")
                .font(.title3.weight(.semibold))
            VStack(alignment: .leading, spacing: 2) {
                Text("Talk Mode")
                    .font(.headline)
                Text(entry.voiceName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "mic.fill")
                .font(.subheadline.weight(.semibold))
        }
    }
}

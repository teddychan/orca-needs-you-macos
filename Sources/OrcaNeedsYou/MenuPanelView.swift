import DragonKit
import NeedsYouCore
import SwiftUI

/// The top of the bell's menu: a header with the count, the Macs checked and Check now, then
/// each waiting item, oldest first, with Open in Orca. Nothing is answered from here. The
/// DragonKit lifecycle items follow below it in the same menu.
struct MenuPanelView: View {
    let model: AppModel
    let now: Date
    let onCheckNow: () -> Void
    let onOpen: (NeedsYouItem) -> Void

    static let width: CGFloat = 380
    private static let maxListHeight: CGFloat = 460

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let message = model.openMessage {
                Label(message, systemImage: "info.circle.fill")
                    .font(.callout)
                    .labelStyle(.titleAndIcon)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                .background(.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            if let problem = Format.problem(model.state) {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.yellow)
                    .labelStyle(.titleAndIcon)
                    .padding(.horizontal, 4)
            }
            if !model.state.items.isEmpty {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(model.state.items) { item in
                            ItemCard(item: item, now: now, onOpen: onOpen)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: Self.maxListHeight)
                .fixedSize(horizontal: false, vertical: model.state.items.count <= 3)
            }
        }
        .padding(12)
        .frame(width: Self.width, alignment: .leading)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Format.header(count: model.state.count))
                    .font(.headline)
                Text(Format.subtitle(model.state, now: now))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Button(action: onCheckNow) {
                Image(systemName: "arrow.clockwise")
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.borderless)
            .disabled(model.isChecking)
            .help(L("app.menu.checkNow"))
            .accessibilityLabel(L("app.menu.checkNow"))
        }
        .padding(.horizontal, 4)
    }
}

private struct ItemCard: View {
    let item: NeedsYouItem
    let now: Date
    let onOpen: (NeedsYouItem) -> Void

    var body: some View {
        let wait = Wait(since: item.since, now: now)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(item.botName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(verbatim: "· " + item.mac.name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(Format.wait(wait))
                    .font(.caption.weight(wait.isLong ? .semibold : .regular))
                    .foregroundStyle(wait.isLong ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
            }
            Text(item.title)
                .font(.callout.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            if let question = item.question {
                Text(question)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button {
                    onOpen(item)
                } label: {
                    Label(L("app.menu.openInOrca"), systemImage: "arrow.up.right")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

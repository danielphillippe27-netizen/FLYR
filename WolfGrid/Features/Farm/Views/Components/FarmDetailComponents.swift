import SwiftUI
import CoreLocation

struct FarmExpandableSection<Content: View>: View {
    let title: String
    let icon: String
    let count: Int?
    @Binding var expanded: Bool
    var summary: String? = nil
    var contentVerticalPadding: CGFloat = 12
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                HapticManager.light()
                withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack {
                    Image(systemName: icon).foregroundColor(.accent)
                    Text(title).font(.subheading).foregroundColor(.text)
                    Spacer()
                    if let summary = summary ?? count.map({ "\($0) total" }) {
                        Text(summary).font(.label).foregroundColor(.muted)
                    }
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.medium)).foregroundColor(.muted)
                }.padding(16).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if expanded {
                VStack(alignment: .leading, spacing: 8) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, contentVerticalPadding)
                    .background(Color.bgTertiary).cornerRadius(8)
                    .padding(.horizontal, 16).padding(.bottom, 16)
            }
        }.background(Color.bgSecondary).cornerRadius(12)
    }
}

struct FarmHeroStatPill: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.flyrHeadline)
                .foregroundStyle(Color.text)
            Text(label)
                .font(.flyrCaption)
                .foregroundStyle(Color.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.bgTertiary)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct FarmDetailSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.subheading)
            .foregroundStyle(Color.text)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

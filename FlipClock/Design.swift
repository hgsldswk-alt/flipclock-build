import SwiftUI
import UIKit

extension Color {
    var hexRGB: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
    static let signal = Color(hex: "E8632B")
}
struct SheetFrame<Content: View>: View {
    let title: String
    private let closeIdentifier: String
    private let closeTitle: String?
    private let maxWidth: CGFloat?
    private let onClose: (() -> Void)?
    private let content: () -> Content
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel

    init(title: String, closeIdentifier: String, closeTitle: String? = nil, onClose: (() -> Void)? = nil, maxWidth: CGFloat? = nil,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.closeIdentifier = closeIdentifier
        self.closeTitle = closeTitle
        self.maxWidth = maxWidth
        self.onClose = onClose
        self.content = content
    }

    var body: some View {
        NavigationStack {
            content().navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if let onClose { onClose() } else { dismiss() }
                    } label: {
                        if let closeTitle {
                            Text(closeTitle).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                .frame(minHeight: 44).contentShape(Rectangle())
                        } else {
                            Image(systemName: "xmark").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())  // 12-08：关闭按钮点按区 44pt
                        }
                    }
                    .accessibilityLabel(closeTitle ?? L.t("关闭"))
                    .accessibilityIdentifier(closeIdentifier)
                } }
        }.frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
            .tint(.signal)
            .alert(L.t("提示"), isPresented: Binding(
                get: { model.message != nil && model.premiumPreviewRequest == nil },
                set: { if !$0 { model.message = nil } }
            )) {
                Button(L.t("好")) { model.message = nil }
            } message: { Text(model.message ?? "") }
            .timerReplacementAlert(model, active: model.sheet != nil)
            .premiumPreviewPrompt(model, active: true)
            .interactiveDismissDisabled(model.premiumPreviewRequest != nil)
    }
}
extension View {
    func primaryAction() -> some View { self.font(.headline).frame(maxWidth: .infinity, minHeight: 48).background(Color.primary, in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(Color(uiColor: .systemBackground)) }

    @MainActor func timerReplacementAlert(_ model: AppModel, active: Bool) -> some View {
        alert(L.t("替换当前计时？"), isPresented: Binding(
            get: { active && model.timerReplacement != nil },
            set: { if !$0 && active { model.timerReplacement = nil } }
        ), presenting: model.timerReplacement) { start in
            Button(L.t("继续原计时"), role: .cancel) { model.keepCurrentTimer() }
                .accessibilityIdentifier("keepCurrentTimer")
            Button(L.t("替换计时"), role: .destructive) {
                model.timerReplacement = nil
                start()
            }.accessibilityIdentifier("confirmTimerReplacement")
        } message: { _ in EmptyView() }
    }

    @MainActor func premiumPreviewPrompt(_ model: AppModel, active: Bool) -> some View {
        let request = active ? model.premiumPreviewRequest : nil
        return self
            .allowsHitTesting(request == nil)
            .accessibilityHidden(request != nil)
            .overlay {
                if let request {
                    PremiumPreviewPanel(confirm: { model.confirmPremiumPreview(request) },
                                        cancel: { model.premiumPreviewRequest = nil })
                }
            }
    }
}

private struct PremiumPreviewPanel: View {
    let confirm: () -> Void
    let cancel: () -> Void
    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea().accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                card
                ScrollView { card }
            }
            .frame(maxWidth: 400)
            .padding(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var card: some View {
        VStack(spacing: 12) {
            Text(L.t("高级功能可免费体验 1 次"))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("premiumPreviewTitle")
                .accessibilityFocused($titleFocused)
            Text(L.t("体验后可一次买断，永久解锁全部高级功能。"))
                .font(.subheadline).foregroundStyle(.secondary)
            Button(action: confirm) { Text(L.t("体验这项功能")).primaryAction() }
                .buttonStyle(.plain).accessibilityIdentifier("confirmPremiumPreview")
            Button(action: cancel) {
                Text(L.t("取消")).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("cancelPremiumPreview")
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Color.primary)
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { cancel() }
        .onAppear { titleFocused = true }
    }
}

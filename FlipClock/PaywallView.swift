import SwiftUI
import StoreKit

struct PaywallView: View {
    @EnvironmentObject private var model: AppModel
    @State private var feedback: PurchaseFeedback?
    private let onContinueFree: (() -> Void)?

    init(onContinueFree: (() -> Void)? = nil) {
        self.onContinueFree = onContinueFree
    }

    var body: some View {
        SheetFrame(title: Launch.isFree ? L.t("翻页时钟") : L.t("解锁高级版"),
                   closeIdentifier: "closePaywall", onClose: onContinueFree, maxWidth: 600) {
            if Launch.isFree {
                Text(L.t("本版本所有功能均可使用。")).font(.title2)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        PremiumUpgradeCard(legacyDays: model.legacyPremiumDaysRemaining, hero: true)
                        VStack(alignment: .leading, spacing: 14) {
                            benefit("paintpalette.fill", color: .brown, title: "全部表盘与配色", detail: "13 款表盘，含辉光管钟面与自定义配色。")
                            benefit("chart.bar.fill", color: .teal, title: "专注记录与导出", detail: "看完整记录和趋势，随时导出 CSV。")
                            benefit("timer", color: .orange, title: "进阶计时与提醒", detail: "自定义番茄钟、分段计次、整点报时和定时夜间模式。")
                            benefit("square.grid.2x2.fill", color: .blue, title: "更多小组件与实时活动", detail: "让时钟和计时出现在桌面、待机和锁屏。")
                            benefit("square.and.arrow.up", color: .green, title: "个性分享", detail: "生成表盘口令，分享去水印桌搭图。")
                        }.padding(16).premiumPanel()
                        comparison
                    }.padding(18).frame(maxWidth: 560).frame(maxWidth: .infinity)
                }
                .background(Color(uiColor: .systemGroupedBackground))
                .safeAreaInset(edge: .bottom, spacing: 0) { purchaseControls }
                .onChange(of: model.data.entitlement.purchasedPro) { _, purchased in
                    if purchased && feedback == .pending { feedback = nil }
                }
            }
        }.task { await model.loadProducts() }
    }

    private func benefit(_ symbol: String, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(color)
                .frame(width: 38, height: 38).background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(L.t(title)).font(.subheadline.weight(.semibold))
                Text(L.t(detail)).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }.accessibilityElement(children: .combine)
    }

    private var comparison: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
            GridRow {
                Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
                Text(L.t("免费版"))
                Text(L.t("高级版")).foregroundStyle(Color.premiumAccent)
            }.font(.subheadline.bold())
            Divider().gridCellUnsizedAxes(.horizontal)
            comparisonRow("时钟表盘", free: "4 款", pro: "13 款与自定义")
            comparisonRow("倒计时预设", free: "最多 5 个", pro: "不限数量")
            comparisonRow("专注记录", free: "最近 7 天", pro: "完整记录与图表")
            comparisonRow("小组件", free: "默认小号", pro: "所有样式与尺寸")
            comparisonRow("提醒", free: "基础计时提醒", pro: "更多提示音与提前提醒")
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).premiumPanel()
    }

    private func comparisonRow(_ title: String, free: String, pro: String) -> some View {
        GridRow(alignment: .top) {
            Text(L.t(title)).fontWeight(.semibold)
            Text(L.t(free)).foregroundStyle(.secondary)
            Text(L.t(pro))
        }.font(.footnote).accessibilityElement(children: .combine)
    }

    private var purchaseControls: some View {
        VStack(spacing: 2) {
            if let feedback {
                Label(feedback.text, systemImage: feedback.symbol)
                    .font(.footnote).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("purchaseFeedback")
            }
            if model.data.entitlement.purchasedPro {
                Label(L.t("已解锁高级版"), systemImage: "checkmark.seal.fill").font(.headline)
            } else if let price = model.proProduct?.displayPrice ?? model.fixtureProPrice {
                Button {
                    Task { feedback = nil; feedback = await model.purchasePro() }
                } label: {
                    Label(L.f("一次买断 · %@ · 永久使用", price), systemImage: "lock.open.fill").font(.headline)
                        .multilineTextAlignment(.center).padding(.horizontal, 12).padding(.vertical, 7)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Color.premiumAccent, in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(.white)
                }.buttonStyle(.plain).disabled(model.proProduct == nil && model.fixturePurchaseFeedback == nil).accessibilityIdentifier("buyPro")
            } else if model.productLoadFailed {
                Text(L.t("暂时无法载入价格，请检查网络后重试。")).font(.footnote).foregroundStyle(.secondary)
                Button(L.t("重试")) { Task { await model.loadProducts() } }.frame(minHeight: 44)
            } else {
                ProgressView().frame(minHeight: 52)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { purchaseNote.fixedSize(); restoreButton.fixedSize() }
                VStack(spacing: 0) { purchaseNote; restoreButton }
            }
            if let onContinueFree {
                Button(action: onContinueFree) {
                    Text(L.t("继续用免费版")).font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("continueFreeOnFirstLaunch")
            }
        }.padding(.horizontal, 18).padding(.top, 10)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
            .background(.regularMaterial)
            .disabled(model.purchasing)
    }

    private var purchaseNote: some View {
        Text(L.t("无订阅、无广告")).font(.footnote).foregroundStyle(.secondary)
    }

    private var restoreButton: some View {
        Button {
            Task { feedback = nil; feedback = await model.restore() }
        } label: {
            Text(L.t("恢复购买")).font(.footnote.weight(.semibold)).foregroundStyle(Color.premiumAccent)
                .frame(minHeight: 44).contentShape(Rectangle())
        }.accessibilityIdentifier("paywallRestore")
    }
}

struct PremiumUpgradeCard: View {
    let legacyDays: Int
    var hero = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { copy; Spacer(minLength: 0); clock }
            VStack(alignment: .leading, spacing: 12) { copy; clock }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(hero ? 20 : 16)
            .foregroundStyle(Color(hex: "402416"))
            .background {
                RoundedRectangle(cornerRadius: 18).fill(LinearGradient(
                    colors: [Color(hex: "F4A071"), Color(hex: "FFF1DF")], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L.t("解锁高级版")).font(hero ? .title2.bold() : .headline)
            Text(L.t("打造你的专属时钟和专注空间。")).font(.footnote)
            if legacyDays > 0 { Text(L.f("高级功能还剩 %d 天", legacyDays)).font(.caption) }
        }
    }

    private var clock: some View {
        ClockPair(first: "10", second: "24", face: Face.find("ink"), configuration: FaceConfiguration(), animated: false)
            .frame(width: hero ? 112 : 80, height: hero ? 57 : 42)
            .accessibilityHidden(true)
    }
}

private extension Color {
    static let premiumAccent = Color(hex: "A94015")
}

private extension View {
    func premiumPanel() -> some View {
        background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
            .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
    }
}

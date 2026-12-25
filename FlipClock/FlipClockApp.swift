import SwiftUI

@main
struct FlipClockApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup {
            ClockView()
                .fullScreenCover(isPresented: Binding(
                    get: { model.showsWelcomePaywall },
                    set: { if !$0 { model.closeWelcome() } }
                )) {
                    PaywallView(onContinueFree: model.closeWelcome)
                        .onAppear { model.markWelcomeShown() }
                }
                .environmentObject(model)
                .environmentObject(model.clockWeather)
                .onOpenURL { model.handleURL($0) }
                .task { await model.start() }
        }
    }
}

// Tube Timer for iPhone: YouTube inside the app, with the same timer, filter, breaks and quizzes as the Mac app.
import SwiftUI
import TubeTimerCore

@main
struct TubeTimerApp: App {
    @StateObject private var model = AppModel.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onAppear { model.start() }
                .onChange(of: phase) { p in model.becameActive(p == .active) }
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var m: AppModel
    @State private var askPIN = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if m.pin.isEmpty || !m.setupDone {
                SetupView()
            } else {
                VStack(spacing: 0) {
                    StatusBar(onParent: { askPIN = true })
                    YouTubeView(controller: m.youtube)
                }
                if m.settings.enabled && m.isLocked && m.screen != .party {
                    LockedView(onParent: { askPIN = true })
                }
                if let s = m.screen {
                    HTMLScreen(page: s.page, params: m.screenParams,
                               onMessage: { k, v in m.message(k, v) },
                               setEval: { m.screenEval = $0 })
                        .id(m.screenID)
                        .ignoresSafeArea()
                        .transition(.opacity)
                }
                if !m.screenReady.isEmpty {
                    Text(m.screenReady)
                        .font(.system(size: 1)).opacity(0.01)
                        .accessibilityIdentifier("screenReady")
                        .allowsHitTesting(false)
                }
                if let b = m.banner {
                    VStack {
                        Text(b)
                            .font(.system(size: 22, weight: .heavy, design: .rounded))
                            .foregroundColor(.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 22).padding(.vertical, 14)
                            .background(RoundedRectangle(cornerRadius: 18).fill(Color.orange))
                            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.black, lineWidth: 3))
                            .padding(.top, 54)
                            .accessibilityIdentifier("banner")
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .sheet(isPresented: $askPIN) {
            PINEntryView { askPIN = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { m.parentOpen = true } }
        }
        .fullScreenCover(isPresented: $m.parentOpen) { ParentView() }
        .onChange(of: m.active) { on in if !on { askPIN = false } }
    }
}

// MARK: - Countdown bar above YouTube

struct StatusBar: View {
    @EnvironmentObject var m: AppModel
    let onParent: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text("🐔").font(.system(size: 26))
            VStack(alignment: .leading, spacing: 2) {
                if !m.settings.enabled {
                    Text("Tube Timer is off")
                } else if m.isLocked {
                    Text("🔒 YouTube unlocks in \(clockStr(m.engine.state.lockedUntil - m.now.timeIntervalSince1970))")
                } else {
                    Text("📺 \(clockStr(m.timeLeft)) left" + (m.playing ? "" : "  ⏸"))
                        .accessibilityIdentifier("timeLeft")
                    if m.settings.filterOn {
                        Text(m.inFunWindow ? "🎉 Fun time \(clockStr(m.funLeft)) left" : "🎉 Fun time \(m.schedule.funWindowText)")
                            .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundColor(m.watchingFun ? .yellow : .white.opacity(0.65))
                    }
                }
            }
            .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
            .foregroundColor(.white)
            Spacer()
            Button(action: onParent) {
                Image(systemName: "lock.fill").font(.system(size: 16, weight: .bold))
                    .padding(10).background(Circle().fill(Color.white.opacity(0.15)))
            }
            .foregroundColor(.white)
            .accessibilityLabel("Parent")
            .accessibilityIdentifier("parentButton")
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .background(Color.black)
        .overlay(Rectangle().fill(m.watchingFun ? Color.yellow : Color.orange).frame(height: 3), alignment: .bottom)
    }
}

// MARK: - Locked (after the dance party, or bedtime)

struct LockedView: View {
    @EnvironmentObject var m: AppModel
    let onParent: () -> Void

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.1, green: 0.04, blue: 0.18), Color(red: 0.3, green: 0.07, blue: 0.4)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 18) {
                Text(m.engine.state.lockReason.contains("night") ? "🌙" : "🐔").font(.system(size: 90))
                Text(m.engine.state.lockReason)
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("lockReason")
                Text(m.engine.state.lockIsDaily ? "YouTube is done for today 🌙"
                     : "YouTube unlocks in \(clockStr(m.engine.state.lockedUntil - m.now.timeIntervalSince1970))")
                    .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundColor(.yellow)
                Text("Go outside, build something, read a book, talk to people! 🏃‍♂️📚🧱")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .foregroundColor(.white.opacity(0.8))
                Button("🔒 Parent", action: onParent)
                    .font(.system(size: 15, weight: .bold))
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Capsule().fill(Color.white.opacity(0.2)))
                    .padding(.top, 20)
                    .accessibilityIdentifier("lockedParent")
            }
            .foregroundColor(.white)
            .padding(28)
        }
    }
}

// MARK: - PIN

struct PINField: View {
    let title: String
    @Binding var text: String
    var body: some View {
        SecureField(title, text: $text)
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .multilineTextAlignment(.center)
            .font(.system(size: 30, weight: .bold, design: .monospaced))
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.12)))
            .onChange(of: text) { v in
                let digits = String(v.filter(\.isNumber).prefix(4))
                if digits != v { text = digits }
            }
    }
}

struct PINEntryView: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) private var dismiss
    let onSuccess: () -> Void
    @State private var pin = ""
    @State private var error = ""

    var body: some View {
        VStack(spacing: 18) {
            Text("🔒 Parent PIN").font(.system(size: 28, weight: .heavy, design: .rounded))
            PINField(title: "4 digits", text: $pin)
                .frame(maxWidth: 220)
                .accessibilityIdentifier("pinEntry")
                .onChange(of: pin) { v in if v.count == 4 { check() } }
            Text(error).foregroundColor(.red).font(.system(size: 15, weight: .semibold))
            Button("Cancel") { dismiss() }.foregroundColor(.white.opacity(0.7))
        }
        .padding(30)
        .presentationDetents([.medium])
    }

    private func check() {
        if m.checkPIN(pin) { onSuccess() } else {
            error = m.pinBlocked ? "Too many wrong tries. Wait a few minutes." : "Wrong PIN"
            pin = ""
        }
    }
}

// MARK: - First run

struct SetupView: View {
    @EnvironmentObject var m: AppModel
    @State private var first = ""
    @State private var second = ""
    @State private var step = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Text("🐔").font(.system(size: 80)).padding(.top, 30)
                Text("Welcome to Tube Timer!").font(.system(size: 30, weight: .heavy, design: .rounded))
                if step == 0 {
                    Text("Create a 4-digit parent PIN. You'll need it to change settings, add time, or turn Tube Timer off. Keep it secret from your kids!")
                        .multilineTextAlignment(.center).foregroundColor(.white.opacity(0.85))
                    PINField(title: "New PIN", text: $first).frame(maxWidth: 220).accessibilityIdentifier("newPIN")
                    PINField(title: "Type it again", text: $second).frame(maxWidth: 220).accessibilityIdentifier("confirmPIN")
                    if second.count == 4 && first != second {
                        Text("The PINs don't match.").foregroundColor(.red)
                    }
                    Button("Save PIN") { m.pin = first; step = 1 }
                        .buttonStyle(BigButton())
                        .disabled(first.count != 4 || first != second)
                        .accessibilityIdentifier("savePIN")
                } else {
                    SetupGuide()
                    Button("Start Tube Timer") { m.setupDone = true }
                        .buttonStyle(BigButton())
                        .accessibilityIdentifier("startButton")
                }
            }
            .foregroundColor(.white)
            .padding(24)
        }
    }
}

/// How to make Tube Timer the only way to watch YouTube on this iPhone.
struct SetupGuide: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Make Tube Timer the only way to watch YouTube").font(.system(size: 20, weight: .heavy, design: .rounded))
            step("1", "Delete the YouTube app from this iPhone.")
            step("2", "Open Settings → Screen Time → Content & Privacy Restrictions and turn it on.")
            step("3", "In Allowed Apps & Features, turn off Safari (and any other browsers). Tube Timer keeps working.")
            step("4", "In App Store Purchases, set Installing Apps to Don't Allow, so YouTube can't come back.")
            step("5", "Set a Screen Time passcode your kid doesn't know.")
            Text("Tip: Settings → Accessibility → Guided Access locks the iPhone to Tube Timer for little ones.")
                .font(.system(size: 14)).foregroundColor(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.08)))
    }

    private func step(_ n: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(n).font(.system(size: 15, weight: .heavy)).frame(width: 26, height: 26)
                .background(Circle().fill(Color.orange)).foregroundColor(.black)
            Text(text).font(.system(size: 16))
        }
    }
}

struct BigButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 20, weight: .heavy, design: .rounded))
            .foregroundColor(.black)
            .padding(.horizontal, 28).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14).fill(enabled ? Color.yellow : Color.gray))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}

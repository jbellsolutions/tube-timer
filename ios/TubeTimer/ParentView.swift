// Parent controls (behind the PIN): today's time, limits, schedule, video filter, activity.
import SwiftUI
import TubeTimerCore

struct ParentView: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var newPIN = ""
    @State private var pinSaved = false

    private var s: Binding<Settings> {
        Binding(get: { m.engine.settings }, set: { m.engine.settings = $0; m.settingsChanged() })
    }

    var body: some View {
        NavigationStack {
            Form {
                today
                timeSection
                scheduleSection
                videosSection
                activitySection
                Section("Preview the kid screens") {
                    Button("🐔 Dance party") { close { m.showPreview("party") } }
                    Button("🙅 Ah ah ah!") { close { m.showPreview("nope") } }
                    Button("✋ Fun-time check") { close { m.showPreview("ask") } }
                    Button("🧠 Earn more time quiz") { close { m.showPreview("earn") } }
                }
                Section("Setup") {
                    NavigationLink("Make Tube Timer the only YouTube") { ScrollView { SetupGuide().padding() }.navigationTitle("Setup") }
                    HStack {
                        PINField(title: "New PIN", text: $newPIN)
                        Button(pinSaved ? "Saved ✓" : "Change PIN") { m.pin = newPIN; newPIN = ""; pinSaved = true }
                            .disabled(newPIN.count != 4)
                    }
                    Toggle("Tube Timer is on", isOn: s.enabled).accessibilityIdentifier("enabledToggle")
                }
                Section {
                    Text("Tube Timer \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")  ·  Everything stays on this iPhone.")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }
            .navigationTitle("Parent controls")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("parentDone") } }
        }
    }

    private func close(_ then: @escaping () -> Void) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: then)
    }

    private var today: some View {
        Section("Today") {
            LabeledContent("YouTube watched", value: "\(fmt(m.engine.state.dailySec)) of \(fmt(m.engine.dailyLimit(m.now)))")
            LabeledContent("This sitting", value: "\(fmt(m.engine.state.sessionSec)) of \(fmt(m.engine.sessionLimit(m.now)))")
            LabeledContent("Fun time left", value: fmt(m.funLeft))
            LabeledContent("Earned with quizzes", value: "\(m.engine.state.earnedToday) of \(kMaxEarnsPerDay)")
            if m.isLocked {
                Text("🔒 " + m.engine.state.lockReason).foregroundColor(.orange)
                Button("End the break now") { m.endBreak() }
            }
            Button("➕ Give 10 more minutes") { m.addExtra() }.accessibilityIdentifier("addExtra")
            Button("Reset today", role: .destructive) { m.resetToday() }
        }
    }

    private var timeSection: some View {
        Section {
            Stepper("Daily limit: \(s.dailyMin.wrappedValue) min", value: s.dailyMin, in: 10...600, step: 10)
            Stepper("Sitting: \(s.sessionMin.wrappedValue) min", value: s.sessionMin, in: 1...240, step: 5)
            Stepper("Break: \(s.lockoutMin.wrappedValue) min", value: s.lockoutMin, in: 1...240, step: 5)
            Stepper("Fun videos: \(s.funMin.wrappedValue) min", value: s.funMin, in: 0...240, step: 5)
            Stepper("Weekend daily limit: \(s.weekendDailyMin.wrappedValue) min", value: s.weekendDailyMin, in: 10...600, step: 10)
            Stepper("Weekend sitting: \(s.weekendSessionMin.wrappedValue) min", value: s.weekendSessionMin, in: 1...240, step: 5)
            Stepper("Weekend fun videos: \(s.weekendFunMin.wrappedValue) min", value: s.weekendFunMin, in: 0...600, step: 10)
        } header: { Text("⏱ Time") } footer: {
            Text("Only real watching counts: the timer runs while a video is playing. After a sitting, the dance party starts and YouTube rests for the break.")
        }
    }

    private var scheduleSection: some View {
        Section {
            DatePicker("Fun videos from", selection: time(s.funStart), displayedComponents: .hourAndMinute)
            DatePicker("Fun videos until", selection: time(s.funEnd), displayedComponents: .hourAndMinute)
            Toggle("Weekends: fun videos all day", isOn: s.weekendFunAllDay)
            DatePicker("YouTube off from", selection: time(s.offStart), displayedComponents: .hourAndMinute)
            DatePicker("YouTube back on at", selection: time(s.offEnd), displayedComponents: .hourAndMinute)
        } header: { Text("🕓 Schedule") } footer: { Text("Set both bedtime times the same to turn bedtime off.") }
    }

    private var videosSection: some View {
        Section {
            Toggle("Video filter", isOn: s.filterOn)
            NavigationLink("Learning categories (\(m.settings.allowedCats.count))") { CategoriesView(settings: s) }
            field("Always-allow channels", s.allowChannels, "Mark Rober, Kurzgesagt")
            field("Always-block channels", s.blockChannels, "channel names, comma separated")
            field("Always-allow topics", s.allowTopics, "paper airplane, origami")
            field("Never-allow topics", s.blockTopics, "kiss, horror")
            VStack(alignment: .leading) {
                Text("🤖 Claude smart filter (optional)").font(.subheadline)
                SecureField("Anthropic API key", text: s.apiKey).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
        } header: { Text("🎓 Videos") } footer: {
            Text("Learning videos are always OK. Entertainment uses the daily fun time. Inappropriate videos are blocked.")
        }
    }

    private var activitySection: some View {
        Section("📝 Activity") {
            if m.engine.state.earnLog.isEmpty && m.engine.state.recentBlocks.isEmpty {
                Text("Nothing yet.").foregroundColor(.secondary)
            }
            ForEach(m.engine.state.earnLog, id: \.self) { Text($0).font(.footnote) }
            ForEach(m.engine.state.recentBlocks, id: \.self) { Text("🙅 " + $0).font(.footnote) }
        }
    }

    private func field(_ title: String, _ b: Binding<String>, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline)
            TextField(hint, text: b, axis: .vertical).textInputAutocapitalization(.never).autocorrectionDisabled()
        }
    }

    /// Minutes after midnight <-> a Date for the time pickers.
    private func time(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0, of: Date()) ?? Date() },
            set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0) })
    }
}

struct CategoriesView: View {
    @Binding var settings: Settings
    var body: some View {
        List(allCategories, id: \.self) { c in
            Toggle(c, isOn: Binding(
                get: { settings.allowedCats.contains(c) },
                set: { on in
                    var cats = settings.allowedCats
                    if on { if !cats.contains(c) { cats.append(c) } } else { cats.removeAll { $0 == c } }
                    settings.allowedCats = cats
                }))
        }
        .navigationTitle("Learning categories")
    }
}

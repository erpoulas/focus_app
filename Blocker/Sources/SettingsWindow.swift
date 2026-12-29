import AppKit
import BlockerCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()
    private var window: NSWindow?
    private var closeObserver: NSObjectProtocol?

    func show(model: AppModel) {
        NSApp.activate()
        if let window {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let controller = NSHostingController(rootView: SettingsView(model: model))
        controller.sizingOptions = [] // fixed size; live fitting crashed AppKit before
        let window = NSWindow(contentViewController: controller)
        window.title = "Blocker Settings"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 560, height: 700))
        window.contentMinSize = NSSize(width: 480, height: 420)
        window.isReleasedWhenClosed = false
        window.center()
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                if let observer = self?.closeObserver { NotificationCenter.default.removeObserver(observer) }
                self?.window = nil // fresh copy of the settings next time
            }
        }
        self.window = window
        window.makeKeyAndOrderFront(nil)
    }
}

// MARK: - Editable copy of the config

/// What the settings window edits. Everything except time limits saves as you go;
/// limits have their own Save button, because a lower limit sticks for the rest of the day.
struct SettingsDraft: Equatable {
    var sites: [String]
    var allow: [String]
    var apps: [String]
    var minutes: Int
    var scheduleOn: Bool
    var days: Set<Weekday>
    var start: Int
    var end: Int
    var limits: [LimitRow]
    var alwaysBlock: [String]

    struct LimitRow: Equatable, Identifiable {
        let id = UUID()
        var sites: [String]
        var hourOn: Bool
        var perHour: Int
        var dayOn: Bool
        var perDay: Int
    }

    init(_ c: Config) {
        sites = c.sites
        allow = c.allow
        apps = c.apps
        alwaysBlock = c.alwaysBlock
        minutes = c.minutes
        scheduleOn = c.schedule != nil
        days = c.schedule?.days ?? [.monday, .tuesday, .wednesday, .thursday, .friday]
        start = c.schedule?.start ?? 9 * 60
        end = c.schedule?.end ?? 17 * 60
        limits = c.limits.map {
            LimitRow(sites: $0.sites, hourOn: $0.perHour != nil, perHour: $0.perHour ?? 5,
                     dayOn: $0.perDay != nil, perDay: $0.perDay ?? 20)
        }
    }

    var scheduleProblem: String? {
        guard scheduleOn else { return nil }
        if days.isEmpty { return "Pick at least one day." }
        if start == end { return "The start and end times can't be the same." }
        return nil
    }

    var limitRows: [TimeLimit] {
        limits.map { TimeLimit(sites: $0.sites, perHour: $0.hourOn ? $0.perHour : nil, perDay: $0.dayOn ? $0.perDay : nil) }
    }

    var limitsProblem: String? {
        if let row = limits.first(where: { !$0.hourOn && !$0.dayOn }) {
            return "Turn on “per hour” or “per day” for \(row.sites.joined(separator: ", "))."
        }
        return nil
    }

    /// The config to save, keeping `limits` as given.
    func config(limits: [TimeLimit]) -> Config? {
        guard scheduleProblem == nil else { return nil }
        var c = Config()
        c.sites = sites
        c.allow = allow
        c.apps = apps
        c.alwaysBlock = alwaysBlock
        c.minutes = minutes
        c.schedule = scheduleOn ? try? Schedule(days: days, start: start, end: end) : nil
        c.limits = limits
        return c
    }
}

// MARK: - Window content

struct SettingsView: View {
    let model: AppModel
    @State private var draft: SettingsDraft

    init(model: AppModel) {
        self.model = model
        _draft = State(initialValue: SettingsDraft(model.config))
    }

    private var limitsChanged: Bool { draft.limitRows != model.config.limits }

    var body: some View {
        Form {
            if model.isBlocking {
                Section {
                    Label("You're in a focus session. Changes will apply when it ends.", systemImage: "hand.raised.fill")
                        .foregroundStyle(.secondary)
                }
            } else if model.configError != nil {
                Section {
                    Label("Your settings file had a mistake. Changing anything here will fix it.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }

            Section("Focus session") {
                Stepper(value: $draft.minutes, in: 5...240, step: 5) {
                    Text("Length: **\(draft.minutes) minutes**")
                }
            }

            Section {
                SiteList(items: $draft.sites, placeholder: "reddit.com")
            } header: {
                Text("Blocked websites")
            } footer: {
                Text("Blocking a site also blocks its subdomains. Add a path like youtube.com/shorts to block only part of a site, or *.tumblr.com for subdomains only.")
            }

            Section {
                SiteList(items: $draft.alwaysBlock, placeholder: "reddit.com")
            } header: {
                Text("Always blocked")
            } footer: {
                Text("Blocked all day, every day, not just during focus sessions. Removing a site takes effect tomorrow.")
            }

            Section {
                SiteList(items: $draft.allow, placeholder: "instagram.com/direct")
            } header: {
                Text("Always allowed")
            } footer: {
                Text("Pages here stay open even if they match a blocked site, an always-blocked site or a used-up time limit. Use * for any one part of an address: reddit.com/r/*/comments opens any Reddit post.")
            }

            Section("Blocked apps") {
                AppList(items: $draft.apps)
            }

            Section {
                ScheduleEditor(draft: $draft)
            } header: {
                Text("Schedule")
            }

            Section {
                LimitsEditor(draft: $draft)
                HStack {
                    if let problem = draft.limitsProblem {
                        Text(problem).foregroundStyle(.red).font(.callout)
                    }
                    Spacer()
                    Button("Revert") { draft.limits = SettingsDraft(model.config).limits }
                        .disabled(!limitsChanged)
                    Button("Save Limits") { saveLimits() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!limitsChanged || draft.limitsProblem != nil)
                }
            } header: {
                Text("Time limits")
            } footer: {
                Text("Time counts while the site is open in Safari or Chrome. The hourly allowance resets on the hour; the daily one at midnight. Lower limits work right away; higher limits, and removed ones, start tomorrow.")
            }

            Section {
                Button("Show Settings File in Finder") { model.showConfigFile() }
                    .buttonStyle(.link)
            }
        }
        .formStyle(.grouped)
        .onChange(of: draft) { _, _ in autosave() }
    }

    /// Everything but limits saves as you change it.
    private func autosave() {
        guard let c = draft.config(limits: model.config.limits), c != model.config else { return }
        model.save(c)
    }

    private func saveLimits() {
        guard let c = draft.config(limits: draft.limitRows) else { return }
        model.save(c)
    }
}

// MARK: - Pieces

/// A list of websites with an "add" field. Entries are tidied: "https://www.Reddit.com/" → "reddit.com".
struct SiteList: View {
    @Binding var items: [String]
    let placeholder: String
    @State private var newText = ""
    @State private var problem: String?

    var body: some View {
        ForEach(items, id: \.self) { item in
            HStack {
                Text(item)
                Spacer()
                RemoveButton { items.removeAll { $0 == item } }
            }
        }
        if items.isEmpty {
            Text("Nothing here yet.").foregroundStyle(.secondary)
        }
        HStack {
            TextField("Website", text: $newText, prompt: Text(placeholder))
                .labelsHidden()
                .onSubmit(add)
            Button("Add", action: add)
                .disabled(newText.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        if let problem {
            Text(problem).foregroundStyle(.red).font(.callout)
        }
    }

    private func add() {
        guard let site = SiteRule.tidy(newText) else {
            problem = "That doesn't look like a website. Try something like \(placeholder)."
            return
        }
        if !items.contains(site) { items.append(site) }
        newText = ""
        problem = nil
    }
}

struct AppList: View {
    @Binding var items: [String]
    @State private var problem: String?

    var body: some View {
        ForEach(items, id: \.self) { bundleID in
            HStack {
                AppLabel(bundleID: bundleID)
                Spacer()
                RemoveButton { items.removeAll { $0 == bundleID } }
            }
        }
        if items.isEmpty {
            Text("No apps blocked.").foregroundStyle(.secondary)
        }
        HStack {
            Button("Choose App…", action: choose)
            Spacer()
        }
        Text("Blocked apps are closed when a session starts, and again if opened. Unsaved work in them may be lost.")
            .font(.caption).foregroundStyle(.secondary)
        if let problem {
            Text(problem).foregroundStyle(.red).font(.callout)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.title = "Choose apps to block"
        panel.prompt = "Block"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK else { return }
        problem = nil
        for url in panel.urls {
            let name = url.deletingPathExtension().lastPathComponent
            guard let id = Bundle(url: url)?.bundleIdentifier else {
                problem = "Couldn't read \(name)."
                continue
            }
            guard AppMatcher.protectedEntries(in: [id]).isEmpty else {
                problem = "\(name) can't be blocked: it's part of macOS or Blocker itself."
                continue
            }
            if !items.contains(where: { $0.lowercased() == id.lowercased() }) { items.append(id) }
        }
    }
}

/// Icon and name for a bundle ID, or the ID itself if the app isn't installed.
struct AppLabel: View {
    let bundleID: String

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        HStack(spacing: 8) {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable().frame(width: 20, height: 20)
                Text(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
            } else {
                Image(systemName: "app.dashed").frame(width: 20, height: 20)
                Text(bundleID).foregroundStyle(.secondary)
            }
        }
    }
}

struct ScheduleEditor: View {
    @Binding var draft: SettingsDraft

    var body: some View {
        Toggle("Block on a schedule", isOn: $draft.scheduleOn)
        if draft.scheduleOn {
            HStack(spacing: 6) {
                ForEach(Weekday.weekOrder, id: \.self) { day in
                    Toggle(day.shortName, isOn: Binding(
                        get: { draft.days.contains(day) },
                        set: { on in if on { draft.days.insert(day) } else { draft.days.remove(day) } }))
                    .toggleStyle(.button)
                }
            }
            DatePicker("From", selection: time($draft.start), displayedComponents: .hourAndMinute)
            DatePicker("Until", selection: time($draft.end), displayedComponents: .hourAndMinute)
            if let problem = draft.scheduleProblem {
                Text(problem).foregroundStyle(.red).font(.callout)
            } else if draft.end < draft.start {
                Text("Runs overnight, ending the next morning.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Minutes after midnight ↔ a Date today, for the time pickers.
    private func time(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60,
                                      second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            })
    }
}

struct LimitsEditor: View {
    @Binding var draft: SettingsDraft
    @State private var newSite = ""
    @State private var problem: String?

    var body: some View {
        ForEach($draft.limits) { $row in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(row.sites.joined(separator: ", ")).font(.headline)
                    Spacer()
                    RemoveButton { draft.limits.removeAll { $0.id == row.id } }
                }
                HStack {
                    Toggle("Per hour", isOn: $row.hourOn)
                    Spacer()
                    Stepper("\(row.perHour) min", value: $row.perHour, in: 1...60)
                        .disabled(!row.hourOn)
                }
                HStack {
                    Toggle("Per day", isOn: $row.dayOn)
                    Spacer()
                    Stepper("\(row.perDay) min", value: $row.perDay, in: 5...1440, step: 5)
                        .disabled(!row.dayOn)
                }
            }
            .padding(.vertical, 4)
        }
        if draft.limits.isEmpty {
            Text("No time limits yet. Add a site to allow, say, 5 minutes an hour and 20 minutes a day.")
                .foregroundStyle(.secondary)
        }
        HStack {
            TextField("Website", text: $newSite, prompt: Text("instagram.com"))
                .labelsHidden()
                .onSubmit(add)
            Button("Add Limit", action: add)
                .disabled(newSite.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        if let problem {
            Text(problem).foregroundStyle(.red).font(.callout)
        }
    }

    private func add() {
        guard let site = SiteRule.tidy(newSite) else {
            problem = "That doesn't look like a website. Try something like instagram.com."
            return
        }
        if !draft.limits.contains(where: { $0.sites == [site] }) {
            draft.limits.append(.init(sites: [site], hourOn: true, perHour: 5, dayOn: true, perDay: 20))
        }
        newSite = ""
        problem = nil
    }
}

struct RemoveButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help("Remove")
    }
}

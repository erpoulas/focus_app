import BlockerCore
import SwiftUI

@main
struct BlockerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: AppModel

    init() {
        Supervisor.takeOverOrExit()
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        MenuBarExtra {
            MenuPanel(model: model)
        } label: {
            if model.isBlocking {
                HStack(spacing: 4) {
                    Image(systemName: "hand.raised.fill")
                    Text(model.timeLeft).monospacedDigit()
                }
            } else {
                Image(systemName: "hand.raised")
            }
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuPanel: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            if model.isBlocking { focusing } else { idle }

            if !model.limits.status.isEmpty {
                LimitsList(statuses: model.limits.status)
            }

            ForEach(model.problems) { problem in
                ProblemCard(problem: problem, model: model)
            }

            HStack {
                Button("Settings…") { SettingsWindow.shared.show(model: model) }
                Spacer()
                if model.isBlocking {
                    Button("Emergency Exit…") { EmergencyExitWindow.shared.show(model: model) }
                } else {
                    Button("Quit") { model.confirmQuit() }
                }
            }
            .buttonStyle(.link)
            .font(.callout)
        }
        .padding(20)
        .frame(width: 280)
    }

    private var idle: some View {
        VStack(spacing: 14) {
            Image(systemName: "hand.raised")
                .font(.system(size: 34)).foregroundStyle(.secondary)
            Text(blockingSummary(model.config, verb: "Will block"))
                .font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                model.startSession()
            } label: {
                Text("Start Focusing · \(model.config.minutes) min")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.config.sites.isEmpty && model.config.apps.isEmpty)

            if !model.limits.alwaysBlocked.isEmpty {
                Label("Always blocked: \(model.limits.alwaysBlocked.joined(separator: ", "))", systemImage: "nosign")
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if let schedule = model.config.schedule {
                Label("Schedule: \(schedule.summary)", systemImage: "calendar")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var focusing: some View {
        VStack(spacing: 6) {
            Text(model.isScheduled ? "Scheduled focus" : "Focus time")
                .font(.headline).foregroundStyle(.secondary)
            Text(model.timeLeft)
                .font(.system(size: 48, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text("until \(model.endTime)")
                .font(.callout).foregroundStyle(.secondary)
            Text(blockingSummary(model.session.snapshot, verb: "Blocking"))
                .font(.callout).foregroundStyle(.secondary)
            if let last = model.lastRedirect {
                Text("Just blocked: \(last)")
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            if model.pendingChanges {
                Text("Changes to your list will apply after this session.")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
            }
        }
    }

    private func blockingSummary(_ config: Config?, verb: String) -> String {
        guard let config else { return "" }
        let sites = config.sites.count, apps = config.apps.count
        if sites == 0 && apps == 0 { return "Your block list is empty.\nOpen Settings to add sites or apps." }
        var parts: [String] = []
        if sites > 0 { parts.append("\(sites) site\(sites == 1 ? "" : "s")") }
        if apps > 0 { parts.append("\(apps) app\(apps == 1 ? "" : "s")") }
        return "\(verb) \(parts.joined(separator: " and "))"
    }
}

/// Shown only when something needs the user's attention.
struct ProblemCard: View {
    let problem: AppModel.Problem
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(problem.title, systemImage: "exclamationmark.triangle.fill")
                .font(.callout.weight(.semibold)).foregroundStyle(.orange)
            Text(problem.detail)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            switch problem.fix {
            case .askPermission: Button("Allow Access") { model.requestAutomation() }
            case .openSettings: Button("Open Settings") { model.openAutomationSettings() }
            case .openConfig: Button("Open Settings") { SettingsWindow.shared.show(model: model) }
            case .none: EmptyView()
            }
        }
        .controlSize(.small)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// "instagram.com — 3 of 5 min this hour · 12 of 20 today"
struct LimitsList: View {
    let statuses: [LimitStatus]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Time limits").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(statuses) { status in
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.sites.joined(separator: ", "))
                        .font(.callout).lineLimit(1).truncationMode(.tail)
                    Text(detail(status))
                        .font(.caption)
                        .foregroundStyle(status.isBlocked ? .red : .secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func detail(_ s: LimitStatus) -> String {
        if s.doneForToday { return "Done for today" }
        if s.doneForHour { return "Done until the next hour" }
        var parts: [String] = []
        if let h = s.perHour { parts.append("\(s.hourUsed / 60) of \(h) min this hour") }
        if let d = s.perDay { parts.append("\(s.dayUsed / 60) of \(d) min today") }
        return parts.joined(separator: " · ")
    }
}

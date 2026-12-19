// Your next events, and a countdown in the last 15 minutes before one starts.

import AppKit
import EventKit
import SwiftUI

struct UpcomingEvent: Equatable {
    var key: String
    var title: String
    var start: Date
    var allDay: Bool
    var tint: Color
}

final class CalendarFeature: Feature {
    @Published private(set) var events: [UpcomingEvent] = []
    @Published private(set) var allowed = false

    private let calendars = EKEventStore()
    private var ticker: Timer?
    private var watching = false

    init() {
        super.init(id: "calendar", name: "Calendar", icon: "calendar",
                   summary: "Your next events, with a countdown before they start", tint: .red)
    }

    override func start() {
        update()
        ticker = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
        guard !watching else { return }
        watching = true
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
    }

    override func stop() {
        ticker?.invalidate()
        ticker = nil
    }

    override func islandOpened() { update() }

    override func page() -> AnyView {
        AnyView(CalendarPage(feature: self))
    }

    func askForAccess() {
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
            NSApplication.shared.activate(ignoringOtherApps: true)
            calendars.requestFullAccessToEvents { @Sendable [weak self] _, _ in
                Task { @MainActor in self?.update() }
            }
        } else {
            let address = "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
            if let url = URL(string: address) { NSWorkspace.shared.open(url) }
        }
    }

    private func update() {
        guard isRunning else { return }
        let now = Date()
        allowed = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        guard allowed else {
            events = []
            compact = nil
            return
        }
        let search = calendars.predicateForEvents(withStart: now, end: now.addingTimeInterval(2 * 86_400),
                                                  calendars: nil)
        let found = calendars.events(matching: search).compactMap { event -> UpcomingEvent? in
            guard let start = event.startDate, let end = event.endDate, end > now else { return nil }
            let tint = event.calendar?.color ?? NSColor.systemBlue
            return UpcomingEvent(key: "\(event.eventIdentifier ?? "")\(start.timeIntervalSince1970)",
                                 title: event.title ?? "Untitled", start: start,
                                 allDay: event.isAllDay, tint: Color(nsColor: tint))
        }
        let next = Array(found.sorted { $0.start < $1.start }.prefix(3))
        if next != events { events = next }

        let soon = found.filter { !$0.allDay && $0.start > now && $0.start.timeIntervalSince(now) < 15 * 60 }
            .min { $0.start < $1.start }
        let item = soon.map { CompactItem(icon: "calendar", until: $0.start, priority: 30) }
        if compact != item { compact = item }
    }
}

struct CalendarPage: View {
    @ObservedObject var feature: CalendarFeature

    var body: some View {
        if !feature.allowed {
            MessagePage(icon: "calendar", title: "Your next events", detail: "Shown here once you allow it.",
                        buttonTitle: "Allow Calendar") { feature.askForAccess() }
        } else if feature.events.isEmpty {
            MessagePage(icon: "calendar", title: "You’re free", detail: "Nothing today or tomorrow.")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(feature.events, id: \.key) { event in
                    row(event)
                }
            }
        }
    }

    private func row(_ event: UpcomingEvent) -> some View {
        HStack(spacing: 10) {
            Capsule().fill(event.tint).frame(width: 4, height: 22)
            Text(event.title)
                .font(.system(size: 14, weight: .medium))
                .lineLimit(1)
            Spacer(minLength: 8)
            Group {
                if event.allDay {
                    Text("All day")
                } else {
                    Text(event.start, format: .dateTime.weekday(.abbreviated).hour().minute())
                }
            }
            .font(.system(size: 12).monospacedDigit())
            .opacity(0.75)
        }
        .frame(height: 28)
    }
}

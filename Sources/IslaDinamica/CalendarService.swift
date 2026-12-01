import EventKit
import SwiftUI

/// Próximos eventos del calendario (EventKit).
final class CalendarService: ObservableObject {
    struct Item: Identifiable { let id: String; let title: String; let start: Date; let end: Date; let allDay: Bool; let color: Color; let location: String? }
    @Published var events: [Item] = []
    @Published var authorized = false
    @Published var denied = false
    private let store = EKEventStore()
    private var timer: Timer?

    func start() {
        let st = EKEventStore.authorizationStatus(for: .event)
        if st == .fullAccess { authorized = true; load(); observe() }
        else if st == .notDetermined { requestAccess() }
        else { denied = true }
    }
    func requestAccess() {
        store.requestFullAccessToEvents { [weak self] ok, _ in
            DispatchQueue.main.async {
                self?.authorized = ok; self?.denied = !ok
                if ok { self?.load(); self?.observe() }
            }
        }
    }
    private func observe() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in self?.load() }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.load() }
    }
    func load() {
        let now = Date(), end = Calendar.current.date(byAdding: .hour, value: 48, to: now)!
        let evs = store.events(matching: store.predicateForEvents(withStart: Calendar.current.startOfDay(for: now), end: end, calendars: nil))
        events = evs.filter { $0.endDate > now }.sorted { $0.startDate < $1.startDate }.prefix(8).map {
            Item(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? "Sin título", start: $0.startDate, end: $0.endDate, allDay: $0.isAllDay,
                 color: Color(nsColor: $0.calendar.color ?? .systemBlue), location: $0.location)
        }
    }
    var next: Item? { events.first { !$0.allDay && $0.end > Date() } }
}

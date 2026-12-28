import AppKit
import AsideCore
import EventKit
import UserNotifications

/// Does what abilities ask for, and describes each change so that the user can allow it.
final class Mac: NSObject, MacAccess, UNUserNotificationCenterDelegate {
    private let store = EKEventStore()

    func reply(to call: String, _ arguments: [Any], for ability: Ability) async throws -> MacReply {
        let text = arguments.first as? String ?? ""
        let fields = arguments.first as? [String: Any] ?? [:]
        switch call {
        case "events", "saveEvent", "deleteEvent":
            guard ability.calendar else { throw Refusal("This ability has no access to the calendar.") }
            try await allowEvents()
        case "reminders", "saveReminder", "deleteReminder":
            guard ability.reminders else { throw Refusal("This ability has no access to the reminders.") }
            try await allowReminders()
        default: break
        }
        switch call {
        case "events": return .value(try events(from: text, to: arguments.dropFirst().first as? String ?? ""))
        case "saveEvent": return .change(try Self.saveEvent(fields, to: try event(fields["id"]), in: store))
        case "deleteEvent": return .change(try delete(event(text)))
        case "reminders": return .value(try await reminders())
        case "saveReminder": return .change(try Self.saveReminder(fields, to: try reminder(fields["id"]), in: store))
        case "deleteReminder": return .change(try delete(reminder(text)))
        case "fetch": return .value(try await Website.read(text, hosts: ability.websites))
        case "openApp": return .change(try open(app: text))
        case "openLink": return .change(try Self.open(link: text))
        case "startTimer":
            return .change(try startTimer(arguments.first as? Double ?? 0, arguments.dropFirst().first as? String ?? ""))
        default: throw Refusal("There is no aside.\(call).")
        }
    }

    // MARK: Calendar

    private func allowEvents() async throws {
        // Without the reason in Info.plist, macOS would quit Aside.
        guard Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") != nil,
              try await store.requestFullAccessToEvents() else {
            throw Refusal("macOS does not let Aside see the calendar. The user can change this in System Settings > Privacy & Security > Calendars.")
        }
    }

    private func events(from start: String, to end: String) throws -> [[String: Any]] {
        guard let start = Self.date(start), let end = Self.date(end), start < end else {
            throw Refusal("events needs two ISO 8601 dates, the earlier one first.")
        }
        let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
        return events.prefix(200).map { event in
            var fields: [String: Any] = [
                "id": Self.id(of: event), "title": event.title ?? "", "start": Self.text(event.startDate),
                "end": Self.text(event.endDate), "allDay": event.isAllDay, "calendar": event.calendar?.title ?? "",
            ]
            if let location = event.location, !location.isEmpty { fields["location"] = location }
            if let notes = event.notes, !notes.isEmpty { fields["notes"] = String(notes.prefix(500)) }
            return fields
        }
    }

    /// All events of a series have the same identifier, so the start goes with it.
    static func id(of event: EKEvent) -> String { "\(event.eventIdentifier ?? "")|\(event.startDate.timeIntervalSince1970)" }

    /// The event with this id, or nil if there is no id because the event is new.
    private func event(_ id: Any?) throws -> EKEvent? {
        guard let id else { return nil }
        let parts = (id as? String ?? "").split(separator: "|")
        guard parts.count == 2, let seconds = Double(parts[1]) else { throw Refusal("This is not the id of an event.") }
        let start = Date(timeIntervalSince1970: seconds)
        let near = store.predicateForEvents(withStart: start.addingTimeInterval(-1), end: start.addingTimeInterval(1), calendars: nil)
        guard let event = store.events(matching: near).first(where: { Self.id(of: $0) == id as? String }) else {
            throw Refusal("There is no such event any more.")
        }
        return event
    }

    static func saveEvent(_ fields: [String: Any], to old: EKEvent?, in store: EKEventStore) throws -> MacReply.Change {
        let event = old ?? EKEvent(eventStore: store)
        let oldTitle = old?.title
        // Nothing is saved before the user allows it, but a changed event must not stay changed if they refuse.
        defer { if let old { old.reset() } }
        let update = {
            if let title = fields["title"] as? String { event.title = title }
            if let allDay = fields["allDay"] as? Bool { event.isAllDay = allDay }
            if let text = fields["start"] as? String {
                guard let start = date(text) else { throw Refusal("start is not an ISO 8601 date.") }
                // Moving an event keeps its length.
                let length = old.map { $0.endDate.timeIntervalSince($0.startDate) } ?? 3600
                event.startDate = start
                if fields["end"] == nil { event.endDate = start.addingTimeInterval(length) }
            }
            if let text = fields["end"] as? String {
                guard let end = date(text) else { throw Refusal("end is not an ISO 8601 date.") }
                event.endDate = end
            }
            if let location = fields["location"] as? String { event.location = location }
            if let notes = fields["notes"] as? String { event.notes = notes }
        }
        try update()
        guard let title = event.title, !title.isEmpty, let start = event.startDate, let end = event.endDate, start <= end else {
            throw Refusal("An event needs a title and a start that is not after its end.")
        }
        var details = [oldTitle.map { $0 == title ? title : "\($0) → \(title)" } ?? title, when(event)]
        if let location = event.location, !location.isEmpty { details.append("Place: \(location)") }
        if fields["notes"] != nil, let notes = event.notes { details.append("Notes: \(notes)") }
        details += warnings(event)
        return .init(title: old == nil ? "Add this event?" : "Change this event?", details: details) {
            try update()
            if event.calendar == nil { event.calendar = store.defaultCalendarForNewEvents }
            try store.save(event, span: .thisEvent, commit: true)
            return ["id": id(of: event)]
        }
    }

    private func delete(_ event: EKEvent?) throws -> MacReply.Change {
        guard let event else { throw Refusal("deleteEvent needs an id.") }
        return .init(title: "Delete this event?", details: [event.title ?? "", Self.when(event)] + Self.warnings(event)) { [store] in
            try store.remove(event, span: .thisEvent, commit: true)
            return "Deleted."
        }
    }

    private static func when(_ event: EKEvent) -> String {
        let (start, end) = (event.startDate!, event.endDate!)
        let sameDay = Calendar.current.isDate(start, inSameDayAs: end)
        let day = Date.FormatStyle(date: .complete, time: .omitted), time = Date.FormatStyle(date: .omitted, time: .shortened)
        if event.isAllDay { return sameDay ? "\(start.formatted(day)), all day" : "\(start.formatted(day)) to \(end.formatted(day))" }
        return "\(start.formatted(day)), \(start.formatted(time)) to \(sameDay ? "" : end.formatted(day) + ", ")\(end.formatted(time))"
    }

    private static func warnings(_ event: EKEvent) -> [String] {
        (event.hasRecurrenceRules ? ["Only this one, not the rest of the series"] : [])
            + (event.hasAttendees ? ["Other people are invited and may get a message about this"] : [])
    }

    // MARK: Reminders

    private func allowReminders() async throws {
        guard Bundle.main.object(forInfoDictionaryKey: "NSRemindersFullAccessUsageDescription") != nil,
              try await store.requestFullAccessToReminders() else {
            throw Refusal("macOS does not let Aside see the reminders. The user can change this in System Settings > Privacy & Security > Reminders.")
        }
    }

    private func reminders() async throws -> [[String: Any]] {
        let open = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { next in
            store.fetchReminders(matching: open) { reminders in
                next.resume(returning: (reminders ?? []).prefix(200).map { reminder in
                    var fields: [String: Any] = [
                        "id": reminder.calendarItemIdentifier, "title": reminder.title ?? "", "list": reminder.calendar?.title ?? "",
                    ]
                    if let due = reminder.dueDateComponents.flatMap(Calendar.current.date(from:)) { fields["due"] = Self.text(due) }
                    if let notes = reminder.notes, !notes.isEmpty { fields["notes"] = String(notes.prefix(500)) }
                    return fields
                })
            }
        }
    }

    private func reminder(_ id: Any?) throws -> EKReminder? {
        guard let id else { return nil }
        guard let reminder = store.calendarItem(withIdentifier: id as? String ?? "") as? EKReminder else {
            throw Refusal("There is no such reminder any more.")
        }
        return reminder
    }

    static func saveReminder(_ fields: [String: Any], to old: EKReminder?, in store: EKEventStore) throws -> MacReply.Change {
        let title = fields["title"] as? String ?? old?.title ?? ""
        guard !title.isEmpty else { throw Refusal("A reminder needs a title.") }
        let due = try (fields["due"] as? String).map {
            guard let date = date($0) else { throw Refusal("due is not an ISO 8601 date.") }
            return date
        }
        let done = fields["done"] as? Bool, notes = fields["notes"] as? String
        var details = [old.map { $0.title == title ? title : "\($0.title ?? "") → \(title)" } ?? title]
        if let due { details.append(due.formatted(date: .complete, time: .shortened)) }
        if let notes { details.append("Notes: \(notes)") }
        if let done { details.append(done ? "Marks it as done" : "Marks it as not done") }
        return .init(title: old == nil ? "Add this reminder?" : "Change this reminder?", details: details) {
            let reminder = old ?? EKReminder(eventStore: store)
            reminder.title = title
            if let notes { reminder.notes = notes }
            if let done { reminder.isCompleted = done }
            if let due {
                reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
                // Without an alarm, the due date passes in silence.
                reminder.alarms = [EKAlarm(absoluteDate: due)]
            }
            if reminder.calendar == nil { reminder.calendar = store.defaultCalendarForNewReminders() }
            try store.save(reminder, commit: true)
            return ["id": reminder.calendarItemIdentifier]
        }
    }

    private func delete(_ reminder: EKReminder?) throws -> MacReply.Change {
        guard let reminder else { throw Refusal("deleteReminder needs an id.") }
        return .init(title: "Delete this reminder?", details: [reminder.title ?? ""]) { [store] in
            try store.remove(reminder, commit: true)
            return "Deleted."
        }
    }

    // MARK: Apps, links and timers

    func launch(_ apps: [URL]) async throws {
        let quietly = NSWorkspace.OpenConfiguration()
        quietly.activates = false
        for app in apps { _ = try await NSWorkspace.shared.openApplication(at: app, configuration: quietly) }
    }

    private func open(app name: String) throws -> MacReply.Change {
        guard let app = Self.findApp(name) else { throw Refusal("There is no app called \(name).") }
        return .init(title: "Open \(app.deletingPathExtension().lastPathComponent)?", details: [app.path]) {
            _ = try await NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
            return "Opened."
        }
    }

    /// Only in the folders for apps, so that a program in Downloads cannot pass for one.
    static func findApp(_ name: String) -> URL? {
        guard !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else { return nil }
        let folders = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities", "/System/Library/CoreServices", "/System/Volumes/Preboot/Cryptexes/App/System/Applications"]
        return folders.map { URL(filePath: $0).appending(path: name.hasSuffix(".app") ? name : "\(name).app") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func open(link: String) throws -> MacReply.Change {
        guard let url = URL(string: link), ["http", "https"].contains(url.scheme?.lowercased()), let host = url.host() else {
            throw Refusal("openLink needs a web address that starts with https://.")
        }
        return .init(title: "Open a page on \(host)?", details: [url.absoluteString]) {
            guard NSWorkspace.shared.open(url) else { throw Refusal("The link could not be opened.") }
            return "Opened."
        }
    }

    private func startTimer(_ seconds: Double, _ title: String) throws -> MacReply.Change {
        guard (1...86_400).contains(seconds) else { throw Refusal("A timer can have 1 second to 24 hours.") }
        // Tests run without an app around them, where asking for the notification center would crash.
        guard Bundle.main.bundleIdentifier != nil else { throw Refusal("Timers work only in the app.") }
        let length = Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        return .init(title: "Start a timer?", details: [length] + (title.isEmpty ? [] : [title])) {
            let center = UNUserNotificationCenter.current()
            guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                throw Refusal("macOS does not let Aside show notifications. The user can change this in System Settings > Notifications.")
            }
            center.delegate = self
            let content = UNMutableNotificationContent()
            content.title = title.isEmpty ? "Time's up" : title
            content.body = "Your timer for \(length) is done."
            content.sound = .default
            try await center.add(UNNotificationRequest(
                identifier: UUID().uuidString, content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
            ))
            return "Started. It ends at \(Date.now.addingTimeInterval(seconds).formatted(date: .omitted, time: .standard))."
        }
    }

    /// Also while a window of Aside is active.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    // MARK: Dates

    /// Code writes dates in several ways: with milliseconds, without a time zone, or only the day.
    static func date(_ text: String) -> Date? {
        let styles: [Date.ISO8601FormatStyle] = [.iso8601, .iso8601.time(includingFractionalSeconds: true)]
        if let date = styles.lazy.compactMap({ try? $0.parse(text) }).first { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return ["yyyy-MM-dd'T'HH:mm:ss.SSSXXX", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"].lazy.compactMap {
            formatter.dateFormat = $0
            return formatter.date(from: text)
        }.first
    }

    private static func text(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle(timeZone: .current)) }
}

/// Reads pages for abilities, without cookies, and only from the hosts the user allowed.
enum Website {
    static func read(_ link: String, hosts: [String]) async throws -> String {
        let url = try check(link, hosts: hosts)
        let session = URLSession(configuration: .ephemeral, delegate: Redirects(hosts: hosts), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: URLRequest(url: url, timeoutInterval: 15))
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            guard data.count <= 1_000_000 else { throw Refusal("The page is bigger than 1 MB.") }
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw Refusal("\(url.host() ?? "The website") answered with status \(status).") }
        return String(decoding: data, as: UTF8.self)
    }

    static func check(_ link: String, hosts: [String]) throws -> URL {
        guard let url = URL(string: link), url.scheme?.lowercased() == "https", url.port == nil || url.port == 443, url.user() == nil,
              let host = url.host()?.lowercased(), hosts.contains(host), link.count <= 2000 else {
            throw Refusal("This ability can only read https pages from \(hosts.isEmpty ? "no website" : hosts.formatted(.list(type: .or))).")
        }
        return url
    }

    private final class Redirects: NSObject, URLSessionTaskDelegate {
        let hosts: [String]
        init(hosts: [String]) { self.hosts = hosts }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
            (try? check(request.url?.absoluteString ?? "", hosts: hosts)) == nil ? nil : request
        }
    }
}

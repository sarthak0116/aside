import AsideCore
import EventKit
import Testing
@testable import Aside

/// Nothing here reads or saves anything in the calendar.
@MainActor
struct MacTests {
    private let store = EKEventStore()

    @Test func describesANewEvent() throws {
        let change = try Mac.saveEvent(
            ["title": "Dentist", "start": "2026-12-29T16:30:00", "location": "Main Street"], to: nil, in: store
        )
        #expect(change.title == "Add this event?")
        #expect(change.details[0] == "Dentist")
        // The rest depends on the region of the Mac.
        #expect(change.details[1].contains("29") && change.details[1].contains("30"))
        #expect(change.details[2] == "Place: Main Street")
        #expect(throws: Refusal.self) { try Mac.saveEvent(["title": "No date"], to: nil, in: store) }
        #expect(throws: Refusal.self) {
            try Mac.saveEvent(["title": "Backwards", "start": "2026-12-29T16:30:00", "end": "2026-12-29T15:30:00"], to: nil, in: store)
        }
    }

    @Test func describesAReminder() throws {
        #expect(try Mac.saveReminder(["title": "Milk"], to: nil, in: store).details == ["Milk"])
        let old = EKReminder(eventStore: store)
        old.title = "Milk"
        let change = try Mac.saveReminder(["title": "Oat milk", "done": true], to: old, in: store)
        #expect(change.details == ["Milk → Oat milk", "Marks it as done"])
        // Not before the user has allowed it.
        #expect(old.title == "Milk")
        #expect(!old.isCompleted)
    }

    @Test func readsDatesInSeveralForms() throws {
        let date = try #require(Mac.date("2026-12-29T11:00:00Z"))
        #expect(Mac.date("2026-12-29T11:00:00.000Z") == date)
        #expect(Mac.date("2026-12-29T16:30:00+05:30") == date)
        #expect(Mac.date("2026-12-29T16:30:00.000+05:30") == date)
        let local = try #require(Mac.date("2026-12-29T16:30"))
        #expect(Calendar.current.component(.hour, from: local) == 16)
        #expect(Calendar.current.component(.day, from: try #require(Mac.date("2026-12-29"))) == 29)
        #expect(Mac.date("tomorrow") == nil)
    }

    @Test func opensOnlyAppsAndWebPages() throws {
        #expect(Mac.findApp("Calculator") != nil)
        #expect(Mac.findApp("../../bin/sh") == nil)
        #expect(Mac.findApp("no such app") == nil)
        #expect(try Mac.open(link: "https://example.com/a?b=c").details == ["https://example.com/a?b=c"])
        for link in ["file:///etc/hosts", "x-apple.systempreferences:", "https://", "example.com"] {
            #expect(throws: Refusal.self) { try Mac.open(link: link) }
        }
    }

    @Test func readsOnlyAllowedWebsites() throws {
        #expect(try Website.check("https://api.example.com/a", hosts: ["api.example.com"]).path() == "/a")
        for link in ["http://api.example.com", "https://example.com", "https://api.example.com:8080", "https://a@api.example.com", "https://api.example.com.evil.com"] {
            #expect(throws: Refusal.self) { try Website.check(link, hosts: ["api.example.com"]) }
        }
    }
}

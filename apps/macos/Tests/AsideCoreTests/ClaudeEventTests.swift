import Foundation
import Testing
@testable import AsideCore

struct ClaudeEventTests {
    private func event(_ json: String) -> ClaudeEvent? { ClaudeEvent(line: Data(json.utf8)) }

    @Test func readsText() {
        #expect(event(#"{"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"text","text":""}}}"#) == .textStarted)
        #expect(event(#"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Can"}}}"#) == .text("Can"))
    }

    @Test func ignoresThinkingAndUnknownLines() {
        #expect(event(#"{"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"thinking"}}}"#) == nil)
        #expect(event(#"{"type":"system","subtype":"init"}"#) == nil)
        #expect(event("not json") == nil)
    }

    /// "default" is another name for one of the others, and older versions have their full name as value.
    @Test func readsTheNamesOfTheModels() {
        #expect(event(#"{"type":"control_response","response":{"subtype":"success","response":{"models":[{"value":"default","displayName":"Default (recommended)"},{"value":"opus","displayName":"Opus 5.6"},{"value":"haiku","displayName":"Haiku 5.5"},{"value":"claude-opus-5-5","displayName":"Opus 5.5"}]}}}"#)
            == .modelNames([.opus: "Opus 5.6", .haiku: "Haiku 5.5"]))
        #expect(event(#"{"type":"control_response","response":{"subtype":"success"}}"#) == nil)
    }

    @Test func readsSearch() {
        #expect(event(#"{"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"tool_use","name":"WebSearch"}}}"#) == .searching)
    }

    @Test func readsLoggedOut() {
        #expect(event(#"{"type":"assistant","error":"authentication_failed","message":{}}"#) == .loggedOut)
    }

    @Test func readsLimitOnlyWhenRejected() {
        #expect(event(#"{"type":"rate_limit_event","rate_limit_info":{"status":"allowed","resetsAt":1798310400}}"#) == nil)
        #expect(event(#"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":1798310400}}"#)
            == .limitReached(resetsAt: Date(timeIntervalSince1970: 1_798_310_400)))
        // The user pays for more than the plan has.
        #expect(event(#"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","isUsingOverage":true}}"#) == nil)
    }

    @Test func reportsOfflineAfterThreeFailedConnections() {
        #expect(event(#"{"type":"system","subtype":"api_retry","attempt":2,"error_status":null}"#) == nil)
        #expect(event(#"{"type":"system","subtype":"api_retry","attempt":3,"error_status":null}"#) == .offline)
        #expect(event(#"{"type":"system","subtype":"api_retry","attempt":3,"error_status":529}"#) == nil)
    }

    @Test func readsResult() {
        #expect(event(#"{"type":"result","is_error":false,"result":"Canberra"}"#) == .finished(error: nil))
        #expect(event(#"{"type":"result","is_error":true,"terminal_reason":"aborted_streaming"}"#) == .finished(error: nil))
        #expect(event(#"{"type":"result","is_error":true,"terminal_reason":"api_error","result":"Oops"}"#) == .finished(error: "Oops"))
    }
}

import Foundation

/// The parts of `claude`'s stream-json output that Aside uses.
public enum ClaudeEvent: Equatable {
    /// What `claude` calls each model, with its version, such as "Opus 5.6".
    case modelNames([ClaudeModel: String])
    case textStarted
    case text(String)
    case searching
    /// Opening a page the user gave a link to.
    case reading
    case building
    /// `claude` waits for an answer to this.
    case server(ServerMessage)
    /// `claude` asks if it may use a tool with this input.
    case permission(PermissionQuestion)
    case loggedOut
    case limitReached(resetsAt: Date?)
    case offline
    case finished(error: String?)

    /// `claude` retries for minutes when it cannot connect. Stop waiting after this many tries.
    static let retriesBeforeOffline = 3

    /// Returns nil for lines Aside does not need.
    public init?(line: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return nil }
        switch json["type"] as? String {
        case "stream_event":
            guard let event = json["event"] as? [String: Any] else { return nil }
            self.init(streamEvent: event)
        case "assistant":
            switch json["error"] as? String {
            case "authentication_failed": self = .loggedOut
            case "rate_limit": self = .limitReached(resetsAt: nil)
            default: return nil
            }
        case "rate_limit_event":
            guard let info = json["rate_limit_info"] as? [String: Any],
                  info["status"] as? String == "rejected",
                  // The plan is used up, but the user pays for more, so the answer still comes.
                  info["isUsingOverage"] as? Bool != true else { return nil }
            let seconds = info["resetsAt"] as? Double
            self = .limitReached(resetsAt: seconds.map(Date.init(timeIntervalSince1970:)))
        case "control_request":
            guard let request = json["request"] as? [String: Any], let id = json["request_id"] as? String else { return nil }
            switch request["subtype"] as? String {
            case "mcp_message":
                guard let body = request["message"] as? NSDictionary else { return nil }
                self = .server(ServerMessage(requestID: id, body: body))
            case "can_use_tool":
                self = .permission(PermissionQuestion(
                    requestID: id, tool: request["tool_name"] as? String ?? "", input: request["input"] as? NSDictionary ?? [:]
                ))
            default: return nil
            }
        case "control_response":
            guard let response = json["response"] as? [String: Any],
                  let details = response["response"] as? [String: Any],
                  let models = details["models"] as? [[String: Any]] else { return nil }
            var names: [ClaudeModel: String] = [:]
            for model in models {
                guard let known = (model["value"] as? String).flatMap(ClaudeModel.init),
                      let name = model["displayName"] as? String, name.hasPrefix(known.name) else { continue }
                names[known] = name
            }
            self = .modelNames(names)
        case "system":
            // A retry without an HTTP status means the server was never reached.
            guard json["subtype"] as? String == "api_retry",
                  json["error_status"] as? Int == nil,
                  let attempt = json["attempt"] as? Int,
                  attempt >= Self.retriesBeforeOffline else { return nil }
            self = .offline
        case "result":
            let wasStopped = (json["terminal_reason"] as? String)?.hasPrefix("aborted") == true
            guard json["is_error"] as? Bool == true, !wasStopped else {
                self = .finished(error: nil)
                return
            }
            self = .finished(error: json["result"] as? String ?? "Claude could not answer.")
        default:
            return nil
        }
    }

    private init?(streamEvent event: [String: Any]) {
        switch event["type"] as? String {
        case "content_block_start":
            let block = event["content_block"] as? [String: Any]
            switch block?["type"] as? String {
            case "text": self = .textStarted
            case "tool_use", "server_tool_use":
                let tool = block?["name"] as? String ?? ""
                if tool.hasSuffix(AbilityTools.build) { self = .building; return }
                // Aside hears which ability it is a moment later.
                if tool.hasSuffix(AbilityTools.use) { return nil }
                self = tool == "WebFetch" ? .reading : .searching
            default: return nil
            }
        case "content_block_delta":
            guard let delta = event["delta"] as? [String: Any],
                  delta["type"] as? String == "text_delta",
                  let text = delta["text"] as? String else { return nil }
            self = .text(text)
        default:
            return nil
        }
    }
}

public struct PermissionQuestion: Equatable {
    let requestID: String
    let tool: String
    let input: NSDictionary
}

using System.Text.Json;
using System.Text.Json.Nodes;

namespace Aside.Core;

/// <summary>The parts of claude's stream-json output that Aside uses.</summary>
public abstract record ClaudeEvent
{
    /// <summary>What claude calls each model, with its version, such as "Opus 5.6".</summary>
    public sealed record ModelNames(IReadOnlyDictionary<ClaudeModel, string> Names) : ClaudeEvent;
    public sealed record TextStarted : ClaudeEvent;
    public sealed record Text(string Value) : ClaudeEvent;
    public sealed record Searching : ClaudeEvent;
    /// <summary>Opening a page the user gave a link to.</summary>
    public sealed record Reading : ClaudeEvent;
    /// <summary>Claude asks if it may use a tool with this input.</summary>
    public sealed record Permission(string RequestId, string Tool, JsonObject Input) : ClaudeEvent;
    public sealed record LoggedOut : ClaudeEvent;
    public sealed record LimitReached(DateTimeOffset? ResetsAt) : ClaudeEvent;
    public sealed record Offline : ClaudeEvent;
    public sealed record Finished(string? Error) : ClaudeEvent;

    /// <summary>claude retries for minutes when it cannot connect. Stop waiting after this many tries.</summary>
    private const int RetriesBeforeOffline = 3;

    /// <summary>Returns null for lines Aside does not need.</summary>
    public static ClaudeEvent? Parse(string line)
    {
        try
        {
            return JsonNode.Parse(line) is JsonObject json ? Parse(json) : null;
        }
        // A value can also have another type than expected.
        catch (Exception error) when (error is JsonException or InvalidOperationException or FormatException)
        {
            return null;
        }
    }

    private static ClaudeEvent? Parse(JsonObject json)
    {
        switch ((string?)json["type"])
        {
            case "stream_event":
                return json["event"] is JsonObject part ? ParseStream(part) : null;
            case "assistant":
                return (string?)json["error"] switch
                {
                    "authentication_failed" => new LoggedOut(),
                    "rate_limit" => new LimitReached(null),
                    _ => null,
                };
            case "rate_limit_event":
                var info = json["rate_limit_info"];
                // With extra usage, the plan is used up but the answer still comes.
                if ((string?)info?["status"] != "rejected" || (bool?)info["isUsingOverage"] == true) return null;
                var seconds = (double?)info["resetsAt"];
                return new LimitReached(seconds is { } value ? DateTimeOffset.FromUnixTimeSeconds((long)value) : null);
            case "control_request":
                var request = json["request"];
                if ((string?)request?["subtype"] != "can_use_tool" || (string?)json["request_id"] is not { } id) return null;
                return new Permission(id, (string?)request["tool_name"] ?? "", request["input"] as JsonObject ?? []);
            case "control_response":
                if (json["response"]?["response"]?["models"] is not JsonArray models) return null;
                var names = new Dictionary<ClaudeModel, string>();
                foreach (var model in Enum.GetValues<ClaudeModel>())
                {
                    var name = models.Where(item => (string?)item?["value"] == model.Id()).Select(item => (string?)item?["displayName"]).FirstOrDefault();
                    if (name?.StartsWith(model.ToString(), StringComparison.Ordinal) == true) names[model] = name;
                }
                return new ModelNames(names);
            case "system":
                // A retry without an HTTP status means the server was never reached.
                return (string?)json["subtype"] == "api_retry" && json["error_status"] is null && (int?)json["attempt"] >= RetriesBeforeOffline
                    ? new Offline() : null;
            case "result":
                var wasStopped = ((string?)json["terminal_reason"])?.StartsWith("aborted", StringComparison.Ordinal) == true;
                return (bool?)json["is_error"] == true && !wasStopped
                    ? new Finished((string?)json["result"] ?? "Claude could not answer.") : new Finished(null);
            default:
                return null;
        }
    }

    private static ClaudeEvent? ParseStream(JsonObject part)
    {
        switch ((string?)part["type"])
        {
            case "content_block_start":
                var block = part["content_block"];
                return (string?)block?["type"] switch
                {
                    "text" => new TextStarted(),
                    "tool_use" or "server_tool_use" => (string?)block["name"] == "WebFetch" ? new Reading() : new Searching(),
                    _ => null,
                };
            case "content_block_delta":
                var delta = part["delta"];
                return (string?)delta?["type"] == "text_delta" && (string?)delta["text"] is { } text ? new Text(text) : null;
            default:
                return null;
        }
    }
}

// Takes the place of claude in tests, so they need no login or network. The question decides what happens.
using System.Text.Json;
using System.Text.Json.Nodes;

Console.InputEncoding = Console.OutputEncoding = new System.Text.UTF8Encoding(false);
var startModel = args[Array.IndexOf(args, "--model") + 1];

void Write(object message) => Console.WriteLine(JsonSerializer.Serialize(message));
void Stream(object part) => Write(new { type = "stream_event", @event = part });
void Block(string type, string? name = null) => Stream(new { type = "content_block_start", content_block = new { type, name } });
void Text(string text) => Stream(new { type = "content_block_delta", delta = new { type = "text_delta", text } });
void Result(bool is_error = false, string terminal_reason = "completed", string result = "") =>
    Write(new { type = "result", is_error, terminal_reason, result });

while (Console.ReadLine() is { } line)
{
    var message = JsonNode.Parse(line)!;
    if (message["type"]!.ToString() == "control_response")
    {
        Text(message["response"]!["response"]!["behavior"]!.ToString());
        Result();
        continue;
    }
    if (message["request"] is { } request)
    {
        switch (request["subtype"]!.ToString())
        {
            case "initialize":
                Write(new { type = "control_response", response = new { response = new { models = new[] { new { value = "opus", displayName = "Opus 5.6" } } } } });
                break;
            case "interrupt":
                Text("late");
                Result(true, "aborted_streaming");
                break;
            case "set_model":
                startModel = request["model"]!.ToString();
                break;
        }
        continue;
    }

    var content = message["message"]!["content"]!.AsArray();
    var question = content[^1]!["text"]!.ToString();
    if (question.Contains("our chat so far")) { Text("reminded"); Result(); }
    else if (question.Contains("which files"))
    {
        Text(string.Join(", ", content.SkipLast(1).Select(file => $"{file!["type"]} {file["title"]} {file["source"]!["media_type"]}")));
        Result();
    }
    else if (question.Contains("hang")) Text("partial");
    else if (question.Contains("which model")) { Text(startModel); Result(); }
    else if (question.Contains("echo")) { Text(question[question.IndexOf("echo", StringComparison.Ordinal)..]); Result(); }
    else if (question.Contains("open page"))
        Write(new { type = "control_request", request_id = "r", request = new { subtype = "can_use_tool", tool_name = "WebFetch", input = new { url = "https://www.example.com/a/" } } });
    else if (question.Contains("logout")) { Write(new { type = "assistant", error = "authentication_failed" }); Result(true, "api_error", "Not logged in"); }
    else if (question.Contains("limit")) { Write(new { type = "rate_limit_event", rate_limit_info = new { status = "rejected", resetsAt = 1_800_000_000 } }); Result(true, "api_error", "Limit"); }
    else if (question.Contains("offline")) Write(new { type = "system", subtype = "api_retry", attempt = 3, error_status = (int?)null });
    else if (question.Contains("search")) { Block("server_tool_use", "WebSearch"); if (!question.Contains("only")) { Block("text"); Text("found"); Result(); } }
    else if (question.Contains("crash")) { Console.Error.WriteLine("warning\nthe reason\n"); return 1; }
    else if (question.Contains("reverse"))
    {
        Block("text");
        Text("**Reverse it**, then join the characters:\n\n```csharp\nvar word = \"hello\";\nvar reversed = string.Concat(word.Reverse());\n```\n\n");
        Text("- `Reverse()` gives you characters.\n- `string.Concat` makes them text again.");
        Result();
    }
    else { Text("Can"); Text("berra"); Result(); }
}
return 0;

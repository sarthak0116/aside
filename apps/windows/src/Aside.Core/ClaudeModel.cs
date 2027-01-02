namespace Aside.Core;

public enum ClaudeModel { Sonnet, Opus, Haiku }

public static class ClaudeModels
{
    /// <summary>What the claude tool calls the model.</summary>
    public static string Id(this ClaudeModel model) => model.ToString().ToLowerInvariant();

    public static string Purpose(this ClaudeModel model) => model switch
    {
        ClaudeModel.Opus => "for hard questions",
        ClaudeModel.Haiku => "fastest",
        _ => "for most questions",
    };
}

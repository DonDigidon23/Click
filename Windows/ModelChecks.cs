using System.Text.Json;

namespace Click;

internal static class ModelChecks
{
    public static void Run()
    {
        var first = ScenarioTemplate.Catalog[1].Make("Первый", "star");
        var second = ScenarioTemplate.Catalog[1].Make("Второй", "bolt");
        Require(first.Id != second.Id && !first.Steps.Select(x => x.Id).Intersect(second.Steps.Select(x => x.Id)).Any(), "Template IDs must be independent.");
        var doc = new LibraryTransfer { Library = new Library { Scenarios = [first, second], Selected = first.Id } };
        doc.Validate();
        var copy = JsonData.Decode(JsonSerializer.SerializeToUtf8Bytes(doc, JsonData.Options));
        Require(copy.SchemaVersion == 2 && copy.Library.Scenarios.Count == 2, "Transfer round-trip failed.");
        var legacy = JsonSerializer.SerializeToUtf8Bytes(new LibraryTransfer { SchemaVersion = 1, Library = doc.Library, Preferences = doc.Preferences }, JsonData.Options);
        Require(JsonData.Decode(legacy).Library.Scenarios.Count == 2, "Schema 1 compatibility failed.");
        var key = new PortableKey("KeyA", ["control", "shift"]);
        Require(InputKeys.Valid(key) && InputKeys.TryVirtual("F8", out var function) && function == Keys.F8, "Portable keys failed.");
        var captured = new ActionStep { Kind = "recording", Seconds = 1, PortableEvents =
            [new(0, "mouseMove", new(100, 100)), new(0.1, "keyDown", Key: key), new(0.2, "keyUp", Key: key)] };
        copy.Library.Scenarios[0].Steps = [captured]; copy.Validate();
        captured.PortableEvents!.Add(new(0.3, "keyDown", Point: new(1, 1), Key: key));
        ExpectFailure(copy.Validate);
        captured.PortableEvents.RemoveAt(captured.PortableEvents.Count - 1);
        captured.PortableEvents.Add(new(0.3, "scroll", new(1, 1)));
        ExpectFailure(copy.Validate);
        captured.PortableEvents.RemoveAt(captured.PortableEvents.Count - 1);
        ExpectFailure(() => { copy.Library.Scenarios[0].Steps.Add(captured); copy.Validate(); });
        copy = JsonData.Decode(JsonSerializer.SerializeToUtf8Bytes(doc, JsonData.Options));
        copy.Preferences.StopFunctionKey = copy.Preferences.PlayFunctionKey;
        ExpectFailure(copy.Validate);
        var invalid = JsonSerializer.SerializeToUtf8Bytes(new LibraryTransfer { SchemaVersion = 999, Library = doc.Library, Preferences = doc.Preferences }, JsonData.Options);
        ExpectFailure(() => JsonData.Decode(invalid));
        ExpectFailure(() => JsonData.Decode(System.Text.Encoding.UTF8.GetBytes("{}")));
        ExpectFailure(() => JsonData.Decode(new byte[JsonData.MaximumBytes + 1]));
        string folder = Path.Combine(Path.GetTempPath(), "click-model-check-" + Guid.NewGuid().ToString("N"));
        try
        {
            string file = Path.Combine(folder, "library.json");
            byte[] data = JsonSerializer.SerializeToUtf8Bytes(doc, JsonData.Options);
            JsonData.AtomicWrite(file, data, true);
            JsonData.AtomicWrite(file, data, true);
            Require(File.ReadAllBytes(file).SequenceEqual(data) && File.Exists(file + ".backup"), "Atomic backup failed.");
        }
        finally { if (Directory.Exists(folder)) Directory.Delete(folder, true); }
        File.WriteAllText(Path.Combine(AppContext.BaseDirectory, "model-checks-passed.txt"), "Shared model checks passed.");
    }
    private static void Require(bool value, string message) { if (!value) throw new InvalidOperationException(message); }
    private static void ExpectFailure(Action action)
    {
        bool failed = false;
        try { action(); } catch { failed = true; }
        Require(failed, "Expected validation rejection.");
    }
}

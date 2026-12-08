using System.Text.Json;
using System.Text.Json.Serialization;

namespace Click;

internal sealed record ScreenPoint(int X, int Y)
{
    public Point Native => new(X, Y);
    public bool Valid => Math.Abs((long)X) <= 1_000_000 && Math.Abs((long)Y) <= 1_000_000;
}
internal sealed record WorkArea(ScreenPoint First, ScreenPoint Second)
{
    public int MinX => Math.Min(First.X, Second.X);
    public int MaxX => Math.Max(First.X, Second.X);
    public int MinY => Math.Min(First.Y, Second.Y);
    public int MaxY => Math.Max(First.Y, Second.Y);
    public bool Valid => First.Valid && Second.Valid && MinX < MaxX && MinY < MaxY;
    public bool Contains(Point p) => Valid && p.X >= MinX && p.X <= MaxX && p.Y >= MinY && p.Y <= MaxY;
    public override string ToString() => $"{MinX}, {MinY} → {MaxX}, {MaxY}";
}
internal sealed record RandomRange(double Lower, double Upper)
{
    public bool Valid(double low, double high) => double.IsFinite(Lower) && double.IsFinite(Upper) &&
        Lower >= low && Upper <= high && Lower <= Upper;
    public double Sample() => Lower + Random.Shared.NextDouble() * (Upper - Lower);
    public override string ToString() => $"{Lower:0.##}–{Upper:0.##}";
}
internal sealed record PortableKey(string Key, List<string> Modifiers);
internal sealed record PortableInputEvent(double Time, string Type, ScreenPoint? Point = null, int? Button = null,
    int? ClickCount = null, PortableKey? Key = null, int? ScrollX = null, int? ScrollY = null);

internal sealed class ActionStep
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Kind { get; set; } = "wait";
    public ScreenPoint? Point { get; set; }
    public string ClickStyle { get; set; } = "left";
    public JsonElement? Stroke { get; set; }
    public string Text { get; set; } = "";
    public double Seconds { get; set; } = 1;
    public double? Distance { get; set; }
    public RandomRange? RandomSeconds { get; set; }
    public double? RandomRadius { get; set; }
    public RandomRange? RandomDistance { get; set; }
    public JsonElement? Events { get; set; }
    public PortableKey? PortableKey { get; set; }
    public List<PortableInputEvent>? PortableEvents { get; set; }

    public string Title => Titles.GetValueOrDefault(Kind, "Неизвестный шаг");
    public static readonly Dictionary<string, string> Titles = new()
    {
        ["nudge"] = "Пошевелить мышью", ["move"] = "Переместить курсор", ["click"] = "Клик мышью",
        ["key"] = "Нажать клавиши", ["text"] = "Ввести текст", ["wait"] = "Пауза", ["recording"] = "Запись действий"
    };
    public string Summary => Kind switch
    {
        "nudge" => $"Сдвиг {RandomDistance?.ToString() ?? (Distance ?? 1).ToString("0.##")} пт · Возврат через {RandomSeconds?.ToString() ?? Seconds.ToString("0.##")} с",
        "move" => Location + Spread,
        "click" => $"{ClickTitle} · {Location}" + Spread,
        "key" => PortableKey is not null ? InputKeys.Label(PortableKey) : "Клавиши macOS — назначьте заново",
        "text" => Text.Replace("\n", " ↵ "),
        "wait" => $"{RandomSeconds?.ToString() ?? Seconds.ToString("0.##")} с",
        "recording" => PortableEvents is not null ? $"{PortableEvents.Count} событий · {Seconds:0.0} с" : "Запись macOS — экспортируйте переносимый формат",
        _ => ""
    };
    private string Location => Point is null ? "В позиции курсора" : $"X {Point.X}   Y {Point.Y}";
    private string Spread => RandomRadius is double r ? $" · Разброс ±{r:0}" : "";
    private string ClickTitle => ClickStyle switch { "right" or "Правый" => "Правый", "double" or "Двойной" => "Двойной", _ => "Левый" };
    public ActionStep Copy() => JsonSerializer.Deserialize<ActionStep>(JsonSerializer.Serialize(this, JsonData.Options), JsonData.Options)!;
    public bool Runnable => Kind switch
    {
        "move" => Point is not null,
        "key" => PortableKey is not null && InputKeys.Valid(PortableKey),
        "text" => Text.Length > 0,
        "recording" => PortableEvents?.Count > 0,
        "wait" => RandomSeconds is not null || Seconds >= 0.05,
        "nudge" => Seconds >= 0.05,
        _ => Titles.ContainsKey(Kind)
    };
}
internal sealed class Scenario
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Name { get; set; } = "";
    public List<ActionStep> Steps { get; set; } = [];
    public string Mode { get; set; } = "once";
    public int Repetitions { get; set; } = 3;
    public WorkArea? Area { get; set; }
    public string? Icon { get; set; }
    public bool Runnable => Steps.Count > 0 && Steps.All(x => x.Runnable);
    public string DisplayIcon => Icon ?? (Steps.FirstOrDefault()?.Kind switch
    {
        "click" => "click", "key" => "keyboard", "text" => "text", "wait" => "clock",
        "recording" => "record", "move" or "nudge" => "mouse", _ => "list"
    });
}
internal sealed class Library
{
    public List<Scenario> Scenarios { get; set; } = [];
    public Guid? Selected { get; set; }
}
internal sealed class AppPreferences
{
    public double LaunchDelay { get; set; } = 3;
    public double RecordingDelay { get; set; } = 3;
    public string Appearance { get; set; } = "system";
    public int RecordFunctionKey { get; set; } = 6;
    public int PlayFunctionKey { get; set; } = 7;
    public int StopFunctionKey { get; set; } = 8;
    public AppPreferences Copy() => JsonSerializer.Deserialize<AppPreferences>(JsonSerializer.Serialize(this, JsonData.Options), JsonData.Options)!;
    public void Validate()
    {
        if (!double.IsFinite(LaunchDelay) || !double.IsFinite(RecordingDelay) || LaunchDelay < 0 || LaunchDelay > 30 ||
            RecordingDelay < 0 || RecordingDelay > 30) throw new InvalidDataException("Задержка должна быть от 0 до 30 секунд.");
        int[] keys = [RecordFunctionKey, PlayFunctionKey, StopFunctionKey];
        if (keys.Any(x => x < 1 || x > 12) || keys.Distinct().Count() != 3)
            throw new InvalidDataException("Выберите три разные горячие клавиши от F1 до F12.");
        if (!new[] { "system", "light", "dark" }.Contains(Appearance))
            throw new InvalidDataException("Неизвестное оформление.");
    }
}
internal sealed class LibraryTransfer
{
    [JsonRequired]
    public string Format { get; set; } = "click-library";
    [JsonRequired]
    public int SchemaVersion { get; set; } = 2;
    [JsonRequired]
    public string SourcePlatform { get; set; } = "windows";
    [JsonRequired]
    public Library Library { get; set; } = new();
    [JsonRequired]
    public AppPreferences Preferences { get; set; } = new();

    public void Validate()
    {
        if (Format != "click-library" || SchemaVersion is not (1 or 2) || !new[] { "macos", "windows" }.Contains(SourcePlatform))
            throw new InvalidDataException("Неподдерживаемый формат библиотеки Click.");
        if (Library is null || Preferences is null || Library.Scenarios is null || Library.Scenarios.Any(x => x is null))
            throw new InvalidDataException("Файл содержит пустые данные.");
        Preferences.Validate();
        if (Library.Scenarios.Count > 1000 || Library.Scenarios.Select(x => x.Id).Distinct().Count() != Library.Scenarios.Count)
            throw new InvalidDataException("Сценариев слишком много или их идентификаторы повторяются.");
        if (Library.Selected is Guid selected && Library.Scenarios.All(x => x.Id != selected))
            throw new InvalidDataException("Выбранный сценарий отсутствует.");
        HashSet<Guid> stepIDs = [];
        long eventCount = 0;
        foreach (var scenario in Library.Scenarios)
        {
            if (scenario.Steps is null || scenario.Steps.Any(x => x is null))
                throw new InvalidDataException("Файл содержит пустой список шагов.");
            if (string.IsNullOrWhiteSpace(scenario.Name) || System.Text.Encoding.UTF8.GetByteCount(scenario.Name) > 2048 ||
                !new[] { "once", "count", "forever", "Один раз", "Несколько раз", "До остановки" }.Contains(scenario.Mode) ||
                scenario.Repetitions < 1 || scenario.Repetitions > 9999 || scenario.Steps.Count > 10000 ||
                scenario.Area is not null && !scenario.Area.Valid)
                throw new InvalidDataException("Некорректные настройки сценария.");
            foreach (var step in scenario.Steps)
            {
                if (!stepIDs.Add(step.Id) || stepIDs.Count > 50000 || !ActionStep.Titles.ContainsKey(step.Kind) ||
                    !double.IsFinite(step.Seconds) || step.Seconds < 0 || step.Seconds > 86400 ||
                    System.Text.Encoding.UTF8.GetByteCount(step.Text ?? "") > 1048576 ||
                    step.Point is not null && !step.Point.Valid ||
                    step.Distance is double distance && (!double.IsFinite(distance) || distance < 1 || distance > 500) ||
                    step.RandomRadius is double radius && (!double.IsFinite(radius) || radius < 0 || radius > 500) ||
                    step.RandomSeconds is not null && !step.RandomSeconds.Valid(0.05, 86400) ||
                    step.RandomDistance is not null && !step.RandomDistance.Valid(1, 500) ||
                    !new[] { "left", "right", "double", "Левый", "Правый", "Двойной" }.Contains(step.ClickStyle) ||
                    step.PortableKey is not null && !InputKeys.Valid(step.PortableKey))
                    throw new InvalidDataException("Сценарий содержит некорректный шаг.");
                if (step.Events is JsonElement raw && raw.ValueKind != JsonValueKind.Null)
                {
                    if (raw.ValueKind != JsonValueKind.Array) throw new InvalidDataException("Некорректная запись macOS.");
                    eventCount += raw.GetArrayLength();
                    if (SourcePlatform != "macos") throw new InvalidDataException("Нативная запись имеет неверную платформу.");
                }
                if (step.Stroke is not null && SourcePlatform != "macos")
                    throw new InvalidDataException("Нативные коды клавиш имеют неверную платформу.");
                if (step.PortableEvents is not null)
                {
                    eventCount += step.PortableEvents.Count;
                    double previous = 0;
                    foreach (var e in step.PortableEvents)
                    {
                        if (e is null || !double.IsFinite(e.Time) || e.Time < previous || e.Time > step.Seconds ||
                            !new[] { "mouseMove", "mouseDown", "mouseUp", "scroll", "keyDown", "keyUp" }.Contains(e.Type) ||
                            e.Point is not null && !e.Point.Valid ||
                            e.Type.StartsWith("mouse") && e.Point is null ||
                            e.Type == "scroll" && (e.Point is null || (e.ScrollX ?? 0) == 0 && (e.ScrollY ?? 0) == 0) ||
                            e.Type == "mouseMove" && (e.Button is not null || e.Key is not null || e.ClickCount is not null || e.ScrollX is not null || e.ScrollY is not null) ||
                            e.Type is "mouseDown" or "mouseUp" && (e.Key is not null || e.ScrollX is not null || e.ScrollY is not null) ||
                            e.Type == "scroll" && (e.Button is not null || e.ClickCount is not null || e.Key is not null) ||
                            e.Type is "keyDown" or "keyUp" && (e.Point is not null || e.Button is not null || e.ClickCount is not null || e.ScrollX is not null || e.ScrollY is not null) ||
                            e.Type is "mouseDown" or "mouseUp" && (e.Button is null || e.Button < 0 || e.Button > 4) ||
                            e.ClickCount is int clicks && (clicks < 1 || clicks > 3) ||
                            e.Type is "keyDown" or "keyUp" && (e.Key is null || !InputKeys.Valid(e.Key)) ||
                            Math.Abs((long)(e.ScrollX ?? 0)) > 100000 || Math.Abs((long)(e.ScrollY ?? 0)) > 100000)
                            throw new InvalidDataException("Некорректное событие записи.");
                        previous = e.Time;
                    }
                }
                if (eventCount > 100000) throw new InvalidDataException("В библиотеке слишком много событий.");
            }
        }
    }

    public IEnumerable<string> Warnings()
    {
        if (Library.Scenarios.Any(x => x.Steps.Any(s => s.Kind == "recording" && s.PortableEvents is null)))
            yield return "Нативные записи macOS нужно экспортировать как переносимые события. До этого их воспроизведение в Windows недоступно.";
        if (Library.Scenarios.Any(x => x.Steps.Any(s => s.Kind == "key" && s.PortableKey is null)))
            yield return "Аппаратные коды клавиш macOS нужно заново назначить или преобразовать при экспорте.";
        if (Library.Scenarios.Any(x => x.Area is not null || x.Steps.Any(s => s.Point is not null)))
            yield return "Проверьте координаты и рабочие области на этом компьютере, особенно при другом масштабе экранов.";
    }
}

internal static class JsonData
{
    public const int MaximumBytes = 32 * 1024 * 1024;
    public static readonly JsonSerializerOptions Options = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase, WriteIndented = true,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull, IgnoreReadOnlyProperties = true, MaxDepth = 64
    };
    public static LibraryTransfer Decode(byte[] data)
    {
        if (data.Length > MaximumBytes) throw new InvalidDataException("Файл превышает 32 МБ.");
        var doc = JsonSerializer.Deserialize<LibraryTransfer>(data, Options) ?? throw new InvalidDataException("Пустой файл.");
        doc.Validate();
        return doc;
    }
    public static byte[] Read(string path)
    {
        if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0) throw new IOException("Символические ссылки не поддерживаются.");
        using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
        if (stream.Length > MaximumBytes) throw new InvalidDataException("Файл превышает 32 МБ.");
        using var memory = new MemoryStream();
        byte[] buffer = new byte[65536];
        int count;
        while ((count = stream.Read(buffer)) > 0)
        {
            if (memory.Length + count > MaximumBytes) throw new InvalidDataException("Файл превышает 32 МБ.");
            memory.Write(buffer, 0, count);
        }
        return memory.ToArray();
    }
    public static void AtomicWrite(string path, byte[] data, bool backup)
    {
        if (data.Length > MaximumBytes) throw new InvalidDataException("Данные превышают 32 МБ.");
        string directory = Path.GetDirectoryName(Path.GetFullPath(path))!;
        Directory.CreateDirectory(directory);
        if (File.Exists(path) && (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0)
            throw new IOException("Символические ссылки не поддерживаются.");
        string temporary = Path.Combine(directory, $".click-{Guid.NewGuid():N}.tmp");
        try
        {
            using (var stream = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None, 65536, FileOptions.WriteThrough))
            {
                stream.Write(data);
                stream.Flush(true);
            }
            if (File.Exists(path)) File.Replace(temporary, path, backup ? path + ".backup" : null);
            else File.Move(temporary, path);
        }
        finally { if (File.Exists(temporary)) File.Delete(temporary); }
    }
}

internal sealed record ScenarioTemplate(string Id, string Title, string Detail, string Icon, Func<List<ActionStep>> Steps, string Mode = "once")
{
    public static readonly IReadOnlyList<ScenarioTemplate> Catalog =
    [
        new("empty", "Пустой сценарий", "Соберите последовательность с нуля.", "list", () => []),
        new("mouse-movement", "Движение мыши", "Небольшой сдвиг с возвратом каждые 20 секунд.", "mouse",
            () => [new() { Kind = "nudge" }, new() { Kind = "wait", Seconds = 19 }], "forever"),
        new("auto-click", "Автоклик", "Левый клик в позиции курсора раз в секунду.", "click",
            () => [new() { Kind = "click" }, new() { Kind = "wait" }], "forever"),
        new("double-click", "Двойной клик", "Один двойной клик в позиции курсора.", "click",
            () => [new() { Kind = "click", ClickStyle = "double" }]),
        new("text-entry", "Ввод текста", "Замените пример своим текстом перед запуском.", "text",
            () => [new() { Kind = "text", Text = "Ваш текст" }])
    ];
    public Scenario Make(string name, string icon) => new() { Name = name, Icon = icon, Steps = Steps(), Mode = Mode };
    public override string ToString() => Title;
}
internal static class ScenarioIcons
{
    public static readonly Dictionary<string, (string Title, string Glyph)> All = new()
    {
        ["list"] = ("Список", "☷"), ["mouse"] = ("Мышь", "↔"), ["click"] = ("Клик", "↖"),
        ["keyboard"] = ("Клавиатура", "⌨"), ["text"] = ("Текст", "T"), ["clock"] = ("Время", "◷"),
        ["repeatCycle"] = ("Повтор", "↻"), ["star"] = ("Избранное", "☆"), ["bolt"] = ("Быстрое действие", "ϟ"),
        ["folder"] = ("Папка", "▱"), ["work"] = ("Работа", "▣"), ["record"] = ("Запись", "●")
    };
    public static string Glyph(string key) => All.GetValueOrDefault(key, (Title: "Список", Glyph: "☷")).Glyph;
}

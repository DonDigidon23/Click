using System.ComponentModel;
using System.Runtime.InteropServices;

namespace Click;

internal static class InputKeys
{
    private static readonly Dictionary<string, Keys> Named = new(StringComparer.Ordinal)
    {
        ["Enter"] = Keys.Enter, ["Tab"] = Keys.Tab, ["Space"] = Keys.Space, ["Backspace"] = Keys.Back,
        ["Escape"] = Keys.Escape, ["Delete"] = Keys.Delete, ["Insert"] = Keys.Insert,
        ["ArrowLeft"] = Keys.Left, ["ArrowRight"] = Keys.Right, ["ArrowUp"] = Keys.Up, ["ArrowDown"] = Keys.Down,
        ["Home"] = Keys.Home, ["End"] = Keys.End, ["PageUp"] = Keys.PageUp, ["PageDown"] = Keys.PageDown,
        ["ShiftLeft"] = Keys.LShiftKey, ["ShiftRight"] = Keys.RShiftKey, ["ControlLeft"] = Keys.LControlKey,
        ["ControlRight"] = Keys.RControlKey, ["AltLeft"] = Keys.LMenu, ["AltRight"] = Keys.RMenu,
        ["MetaLeft"] = Keys.LWin, ["MetaRight"] = Keys.RWin, ["CapsLock"] = Keys.CapsLock,
        ["Backquote"] = Keys.Oemtilde, ["Minus"] = Keys.OemMinus, ["Equal"] = Keys.Oemplus,
        ["BracketLeft"] = Keys.OemOpenBrackets, ["BracketRight"] = Keys.OemCloseBrackets, ["Backslash"] = Keys.OemPipe,
        ["Semicolon"] = Keys.OemSemicolon, ["Quote"] = Keys.OemQuotes, ["Comma"] = Keys.Oemcomma,
        ["Period"] = Keys.OemPeriod, ["Slash"] = Keys.OemQuestion, ["NumpadAdd"] = Keys.Add,
        ["NumpadSubtract"] = Keys.Subtract, ["NumpadMultiply"] = Keys.Multiply, ["NumpadDivide"] = Keys.Divide,
        ["NumpadDecimal"] = Keys.Decimal, ["NumLock"] = Keys.NumLock, ["PrintScreen"] = Keys.PrintScreen,
        ["ScrollLock"] = Keys.Scroll, ["Pause"] = Keys.Pause, ["ContextMenu"] = Keys.Apps
    };
    public static bool TryVirtual(string key, out Keys value)
    {
        if (Named.TryGetValue(key, out value)) return true;
        if (key.Length == 4 && key.StartsWith("Key") && key[3] is >= 'A' and <= 'Z') { value = (Keys)key[3]; return true; }
        if (key.Length == 6 && key.StartsWith("Digit") && key[5] is >= '0' and <= '9') { value = (Keys)key[5]; return true; }
        if (key.Length == 7 && key.StartsWith("Numpad") && key[6] is >= '0' and <= '9') { value = Keys.NumPad0 + (key[6] - '0'); return true; }
        if (key.StartsWith('F') && int.TryParse(key.AsSpan(1), out int number) && number is >= 1 and <= 24)
        { value = Keys.F1 + number - 1; return true; }
        return false;
    }
    public static string? Portable(Keys key)
    {
        key &= Keys.KeyCode;
        if (key is >= Keys.A and <= Keys.Z) return "Key" + (char)key;
        if (key is >= Keys.D0 and <= Keys.D9) return "Digit" + (char)key;
        if (key is >= Keys.NumPad0 and <= Keys.NumPad9) return "Numpad" + ((int)key - (int)Keys.NumPad0);
        if (key is >= Keys.F1 and <= Keys.F24) return "F" + ((int)key - (int)Keys.F1 + 1);
        return Named.FirstOrDefault(x => x.Value == key).Key;
    }
    public static bool Valid(PortableKey key) => key is not null && key.Key is not null && TryVirtual(key.Key, out _) &&
        key.Modifiers is not null && key.Modifiers.Count <= 4 && key.Modifiers.Distinct().Count() == key.Modifiers.Count &&
        key.Modifiers.All(x => x is "control" or "alt" or "shift" or "meta");
    public static string Label(PortableKey key) => string.Join("+", key.Modifiers.Select(x => x switch
    { "control" => "Ctrl", "alt" => "Alt", "shift" => "Shift", "meta" => "Win", _ => x }).Append(key.Key.Replace("Key", "").Replace("Digit", "")));
    public static bool Modifier(Keys key) => key is Keys.LShiftKey or Keys.RShiftKey or Keys.LControlKey or Keys.RControlKey or
        Keys.LMenu or Keys.RMenu or Keys.LWin or Keys.RWin;
    public static List<string> CurrentModifiers()
    {
        List<string> result = [];
        if (Down(Keys.LControlKey) || Down(Keys.RControlKey)) result.Add("control");
        if (Down(Keys.LMenu) || Down(Keys.RMenu)) result.Add("alt");
        if (Down(Keys.LShiftKey) || Down(Keys.RShiftKey)) result.Add("shift");
        if (Down(Keys.LWin) || Down(Keys.RWin)) result.Add("meta");
        return result;
    }
    private static bool Down(Keys key) => (GetAsyncKeyState((int)key) & 0x8000) != 0;
    [DllImport("user32.dll")] private static extern short GetAsyncKeyState(int key);
}

internal static class NativeInput
{
    internal static readonly UIntPtr Marker = new(0x434C4943);
    [StructLayout(LayoutKind.Sequential)] private struct MouseInput
    { public int X, Y; public uint Data, Flags, Time; public UIntPtr Extra; }
    [StructLayout(LayoutKind.Sequential)] private struct KeyboardInput
    { public ushort Key, Scan; public uint Flags, Time; public UIntPtr Extra; }
    [StructLayout(LayoutKind.Explicit)] private struct InputUnion
    {
        [FieldOffset(0)] public MouseInput Mouse;
        [FieldOffset(0)] public KeyboardInput Keyboard;
    }
    [StructLayout(LayoutKind.Sequential)] private struct Input { public uint Type; public InputUnion Value; }
    [DllImport("user32.dll", SetLastError = true)] private static extern uint SendInput(uint count, Input[] input, int size);

    private static void Send(Input input)
    {
        Input[] events = [input];
        if (SendInput(1, events, Marshal.SizeOf<Input>()) != 1)
            throw new Win32Exception(Marshal.GetLastWin32Error(), "Windows отклонила ввод. Приложение с повышенными правами может требовать такой же уровень доступа.");
    }
    private static void Mouse(uint flags, uint data = 0, int x = 0, int y = 0) =>
        Send(new Input { Type = 0, Value = new InputUnion { Mouse = new MouseInput { X = x, Y = y, Flags = flags, Data = data, Extra = Marker } } });
    public static void Move(Point point)
    {
        var desktop = SystemInformation.VirtualScreen;
        int x = (int)Math.Round((point.X - desktop.Left) * 65535.0 / Math.Max(1, desktop.Width - 1));
        int y = (int)Math.Round((point.Y - desktop.Top) * 65535.0 / Math.Max(1, desktop.Height - 1));
        Mouse(0x8000 | 0x4000 | 0x0001, x: x, y: y);
    }
    public static void Button(int button, bool down)
    {
        uint flags = button switch { 0 => down ? 0x0002u : 0x0004u, 1 => down ? 0x0008u : 0x0010u,
            2 => down ? 0x0020u : 0x0040u, _ => down ? 0x0080u : 0x0100u };
        Mouse(flags, button >= 3 ? (uint)(button - 2) : 0);
    }
    public static void Scroll(int x, int y)
    {
        if (y != 0) Mouse(0x0800, unchecked((uint)(y * 120)));
        if (x != 0) Mouse(0x1000, unchecked((uint)(x * 120)));
    }
    public static void Key(Keys key, bool down)
    {
        bool extended = key is Keys.RControlKey or Keys.RMenu or Keys.LWin or Keys.RWin or Keys.Insert or Keys.Delete or
            Keys.Home or Keys.End or Keys.PageUp or Keys.PageDown or Keys.Left or Keys.Right or Keys.Up or Keys.Down or Keys.Divide;
        Send(new Input { Type = 1, Value = new InputUnion { Keyboard = new KeyboardInput
        { Key = (ushort)key, Flags = (down ? 0u : 2u) | (extended ? 1u : 0u), Extra = Marker } } });
    }
    public static void Unicode(char value, bool down) =>
        Send(new Input { Type = 1, Value = new InputUnion { Keyboard = new KeyboardInput
        { Scan = value, Flags = 4u | (down ? 0u : 2u), Extra = Marker } } });
}

internal sealed class Playback
{
    private readonly HashSet<Keys> heldKeys = [];
    private readonly HashSet<int> heldButtons = [];
    private WorkArea? area;
    private static Keys ModifierKey(string modifier) => modifier switch
    { "control" => Keys.LControlKey, "alt" => Keys.LMenu, "shift" => Keys.LShiftKey, _ => Keys.LWin };
    public async Task Run(Scenario scenario, Action<int, int> progress, CancellationToken token)
    {
        area = scenario.Area;
        if (!scenario.Runnable) throw new InvalidDataException("Проверьте шаги. Нативные события macOS требуют переносимого экспорта.");
        foreach (var e in scenario.Steps.SelectMany(s => s.PortableEvents ?? []))
            if (e.Point is not null) Check(e.Point.Native);
        int? limit = scenario.Mode switch { "once" or "Один раз" => 1, "count" or "Несколько раз" => scenario.Repetitions, _ => null };
        int cycle = 0;
        try
        {
            while (limit is null || cycle < limit)
            {
                cycle++;
                var started = System.Diagnostics.Stopwatch.StartNew();
                for (int index = 0; index < scenario.Steps.Count; index++)
                {
                    token.ThrowIfCancellationRequested();
                    progress(cycle, index);
                    await Perform(scenario.Steps[index], token);
                    if (scenario.Steps[index].Kind is not ("wait" or "nudge" or "recording"))
                        await Task.Delay(65, token);
                }
                if (started.ElapsedMilliseconds < 80) await Task.Delay(80 - (int)started.ElapsedMilliseconds, token);
            }
        }
        finally { ReleaseAll(); }
    }
    private void Check(Point point)
    {
        if (!Screen.AllScreens.Any(x => x.Bounds.Contains(point))) throw new InvalidDataException("Точка вне подключённых экранов.");
        if (area is not null && !area.Contains(point)) throw new InvalidDataException("Остановлено: действие за границами рабочей области.");
    }
    private Point Target(Point point, double? spread)
    {
        Check(point);
        if (spread is not > 0) return point;
        int radius = (int)spread;
        int minX = Math.Max(point.X - radius, area?.MinX ?? int.MinValue);
        int maxX = Math.Min(point.X + radius, area?.MaxX ?? int.MaxValue);
        int minY = Math.Max(point.Y - radius, area?.MinY ?? int.MinValue);
        int maxY = Math.Min(point.Y + radius, area?.MaxY ?? int.MaxValue);
        for (int i = 0; i < 100; i++)
        {
            var target = new Point(Random.Shared.Next(minX, maxX + 1), Random.Shared.Next(minY, maxY + 1));
            if (Screen.AllScreens.Any(x => x.Bounds.Contains(target))) return target;
        }
        return point;
    }
    private static Task Delay(double seconds, CancellationToken token) => Task.Delay(TimeSpan.FromSeconds(seconds), token);
    private void Down(Keys key) { NativeInput.Key(key, true); heldKeys.Add(key); }
    private void Up(Keys key) { NativeInput.Key(key, false); heldKeys.Remove(key); }
    private void Mouse(int button, bool down)
    {
        NativeInput.Button(button, down);
        if (down) heldButtons.Add(button); else heldButtons.Remove(button);
    }
    private async Task Perform(ActionStep step, CancellationToken token)
    {
        Point origin;
        switch (step.Kind)
        {
            case "wait": await Delay(step.RandomSeconds?.Sample() ?? step.Seconds, token); break;
            case "move":
                NativeInput.Move(Target(step.Point!.Native, step.RandomRadius));
                break;
            case "click":
                origin = Target(step.Point?.Native ?? Cursor.Position, step.RandomRadius);
                NativeInput.Move(origin);
                int button = step.ClickStyle is "right" or "Правый" ? 1 : 0;
                Mouse(button, true); Mouse(button, false);
                if (step.ClickStyle is "double" or "Двойной")
                {
                    await Task.Delay(55, token); Check(Cursor.Position); Check(origin);
                    NativeInput.Move(origin); Mouse(button, true); Mouse(button, false);
                }
                break;
            case "nudge":
                origin = Cursor.Position;
                Check(origin);
                int distance = (int)Math.Round(step.RandomDistance?.Sample() ?? step.Distance ?? 1);
                var target = new Point(origin.X + distance, origin.Y);
                if (!Screen.AllScreens.Any(s => s.Bounds.Contains(target)) || area is not null && !area.Contains(target))
                    target = new Point(origin.X - distance, origin.Y);
                Check(target);
                NativeInput.Move(target);
                try { await Delay(step.RandomSeconds?.Sample() ?? step.Seconds, token); }
                finally { if (Cursor.Position == target) NativeInput.Move(origin); }
                break;
            case "text":
                foreach (char character in step.Text)
                {
                    token.ThrowIfCancellationRequested(); Check(Cursor.Position);
                    NativeInput.Unicode(character, true); NativeInput.Unicode(character, false);
                    await Task.Delay(1, token);
                }
                break;
            case "key":
                Check(Cursor.Position);
                var key = step.PortableKey!;
                foreach (var modifier in key.Modifiers) Down(ModifierKey(modifier));
                InputKeys.TryVirtual(key.Key, out Keys virtualKey);
                Down(virtualKey); Up(virtualKey);
                foreach (var modifier in key.Modifiers.AsEnumerable().Reverse()) Up(ModifierKey(modifier));
                break;
            case "recording":
                var clock = System.Diagnostics.Stopwatch.StartNew();
                foreach (var e in step.PortableEvents!)
                {
                    double wait = e.Time - clock.Elapsed.TotalSeconds;
                    if (wait > 0) await Delay(wait, token);
                    token.ThrowIfCancellationRequested();
                    if (e.Point is not null) { Check(e.Point.Native); NativeInput.Move(e.Point.Native); }
                    else Check(Cursor.Position);
                    switch (e.Type)
                    {
                        case "mouseDown": Mouse(e.Button!.Value, true); break;
                        case "mouseUp": Mouse(e.Button!.Value, false); break;
                        case "scroll": NativeInput.Scroll(e.ScrollX ?? 0, e.ScrollY ?? 0); break;
                        case "keyDown":
                            InputKeys.TryVirtual(e.Key!.Key, out Keys down);
                            if (!InputKeys.Modifier(down))
                                foreach (var modifier in e.Key.Modifiers)
                                {
                                    var mod = ModifierKey(modifier);
                                    if (!heldKeys.Contains(mod)) Down(mod);
                                }
                            Down(down);
                            break;
                        case "keyUp":
                            InputKeys.TryVirtual(e.Key!.Key, out Keys up); Up(up); break;
                    }
                }
                double tail = step.Seconds - clock.Elapsed.TotalSeconds;
                if (tail > 0) await Delay(tail, token);
                ReleaseAll();
                break;
        }
    }
    private void ReleaseAll()
    {
        foreach (var key in heldKeys.ToArray()) { try { NativeInput.Key(key, false); } catch { } }
        foreach (int button in heldButtons.ToArray()) { try { NativeInput.Button(button, false); } catch { } }
        heldKeys.Clear(); heldButtons.Clear();
    }
}

internal sealed class GlobalHotKeys : IDisposable
{
    private readonly IntPtr window;
    public GlobalHotKeys(IntPtr window) { this.window = window; }
    [DllImport("user32.dll", SetLastError = true)] private static extern bool RegisterHotKey(IntPtr window, int id, uint modifiers, uint key);
    [DllImport("user32.dll")] private static extern bool UnregisterHotKey(IntPtr window, int id);
    public List<string> Install(AppPreferences preferences)
    {
        Dispose();
        List<string> warnings = [];
        int[] keys = [preferences.RecordFunctionKey, preferences.PlayFunctionKey, preferences.StopFunctionKey];
        bool stopAvailable = false;
        for (int i = 0; i < keys.Length; i++)
        {
            bool installed = RegisterHotKey(window, i + 1, 0x4000, (uint)(0x70 + keys[i] - 1));
            if (!installed) warnings.Add($"F{keys[i]} занята другой программой.");
            if (i == 2) stopAvailable = installed;
        }
        bool fallback = RegisterHotKey(window, 4, 0x4000 | 1 | 2 | 8, (uint)Keys.K);
        if (!fallback) warnings.Add("Сочетание Ctrl+Alt+Win+K занято.");
        if (!stopAvailable && !fallback) { Dispose(); throw new InvalidOperationException("Не удалось подключить ни одну глобальную команду остановки."); }
        return warnings;
    }
    public void Dispose() { for (int i = 1; i <= 4; i++) UnregisterHotKey(window, i); }
}

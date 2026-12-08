using System.Diagnostics;
using System.Runtime.InteropServices;

namespace Click;

internal sealed class Recorder : IDisposable
{
    private delegate IntPtr Hook(int code, IntPtr message, IntPtr data);
    [StructLayout(LayoutKind.Sequential)] private struct MouseData
    { public Point Point; public uint MouseInfo, Flags, Time; public UIntPtr Extra; }
    [StructLayout(LayoutKind.Sequential)] private struct KeyData
    { public uint Key, Scan, Flags, Time; public UIntPtr Extra; }
    [DllImport("user32.dll", SetLastError = true)] private static extern IntPtr SetWindowsHookEx(int type, Hook hook, IntPtr module, uint thread);
    [DllImport("user32.dll")] private static extern bool UnhookWindowsHookEx(IntPtr hook);
    [DllImport("user32.dll")] private static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr message, IntPtr data);
    [DllImport("kernel32.dll")] private static extern IntPtr GetModuleHandle(string? name);

    private readonly Hook mouseCallback;
    private readonly Hook keyboardCallback;
    private readonly HashSet<Keys> controls;
    private readonly Action<string> failure;
    private readonly List<PortableInputEvent> events = [];
    private readonly Stopwatch clock = new();
    private IntPtr mouseHook, keyboardHook;
    private double lastMotion = -1;
    private PortableInputEvent? pending;
    private int wheelX, wheelY;
    private Point lastClick;
    private int lastButton = -1, clickCount = 1;
    private double lastClickTime;
    private bool failed;
    private readonly int maximumEvents;

    public Recorder(AppPreferences preferences, Action<string> failure, int maximumSerializedBytes = 16 * 1024 * 1024, int maximumEvents = 100000)
    {
        controls = [Keys.F1 + preferences.RecordFunctionKey - 1, Keys.F1 + preferences.PlayFunctionKey - 1, Keys.F1 + preferences.StopFunctionKey - 1];
        this.failure = failure;
        if (maximumSerializedBytes < 4096 || maximumSerializedBytes > JsonData.MaximumBytes || maximumEvents < 1 || maximumEvents > 100000)
            throw new InvalidDataException("Недостаточно места для записи.");
        // Typed events contain only bounded key names and scalar fields. This
        // conservative allowance includes their indented JSON representation.
        this.maximumEvents = Math.Min(maximumEvents, maximumSerializedBytes / 512);
        mouseCallback = Mouse;
        keyboardCallback = Keyboard;
    }
    public int Count => events.Count;
    public double DurationSeconds => clock.Elapsed.TotalSeconds;
    public void Start()
    {
        clock.Restart();
        var module = GetModuleHandle(null);
        mouseHook = SetWindowsHookEx(14, mouseCallback, module, 0);
        keyboardHook = SetWindowsHookEx(13, keyboardCallback, module, 0);
        if (mouseHook == IntPtr.Zero || keyboardHook == IntPtr.Zero)
        {
            Dispose();
            throw new InvalidOperationException("Windows не удалось подключить запись ввода.");
        }
    }
    private IntPtr Mouse(int code, IntPtr message, IntPtr data)
    {
        if (code >= 0 && !failed)
        {
            try
            {
                var value = Marshal.PtrToStructure<MouseData>(data);
                if ((value.Flags & 1) == 0 && value.Extra != NativeInput.Marker)
                {
                    int type = message.ToInt32();
                    var point = new ScreenPoint(value.Point.X, value.Point.Y);
                    int? button = type switch
                    {
                        0x0201 or 0x0202 => 0, 0x0204 or 0x0205 => 1,
                        0x0207 or 0x0208 => 2, 0x020B or 0x020C => 2 + (int)(value.MouseInfo >> 16), _ => null
                    };
                    if (type == 0x0200) Add(new(clock.Elapsed.TotalSeconds, "mouseMove", point), motion: true);
                    else if (button is not null)
                    {
                        bool down = type is 0x0201 or 0x0204 or 0x0207 or 0x020B;
                        if (down)
                        {
                            double elapsed = clock.Elapsed.TotalSeconds;
                            bool nearby = Math.Abs(value.Point.X - lastClick.X) <= SystemInformation.DoubleClickSize.Width &&
                                Math.Abs(value.Point.Y - lastClick.Y) <= SystemInformation.DoubleClickSize.Height;
                            clickCount = lastButton == button && elapsed - lastClickTime <= SystemInformation.DoubleClickTime / 1000.0 && nearby && clickCount == 1 ? 2 : 1;
                            lastButton = button.Value; lastClick = value.Point; lastClickTime = elapsed;
                        }
                        Add(new(clock.Elapsed.TotalSeconds, down ? "mouseDown" : "mouseUp", point, button, clickCount));
                    }
                    else if (type is 0x020A or 0x020E)
                    {
                        int delta = unchecked((short)(value.MouseInfo >> 16));
                        if (type == 0x020A) wheelY += delta; else wheelX += delta;
                        int y = wheelY / 120, x = wheelX / 120;
                        wheelY %= 120; wheelX %= 120;
                        if (x != 0 || y != 0) Add(new(clock.Elapsed.TotalSeconds, "scroll", point, ScrollX: x, ScrollY: y));
                    }
                }
            }
            catch { Fail("Запись прервана из-за ошибки обработки мыши."); }
        }
        return CallNextHookEx(mouseHook, code, message, data);
    }
    private IntPtr Keyboard(int code, IntPtr message, IntPtr data)
    {
        if (code >= 0 && !failed)
        {
            try
            {
                var value = Marshal.PtrToStructure<KeyData>(data);
                if ((value.Flags & 0x10) == 0 && value.Extra != NativeInput.Marker)
                {
                    Keys key = (Keys)value.Key;
                    if (key == Keys.ControlKey) key = (value.Flags & 1) != 0 ? Keys.RControlKey : Keys.LControlKey;
                    if (key == Keys.Menu) key = (value.Flags & 1) != 0 ? Keys.RMenu : Keys.LMenu;
                    if (key == Keys.ShiftKey) key = value.Scan == 0x36 ? Keys.RShiftKey : Keys.LShiftKey;
                    var modifiers = InputKeys.CurrentModifiers();
                    bool fallback = key == Keys.K && modifiers.Contains("control") && modifiers.Contains("alt") && modifiers.Contains("meta");
                    if (!controls.Contains(key) && !fallback && InputKeys.Portable(key) is string portable)
                    {
                        bool down = message.ToInt32() is 0x0100 or 0x0104;
                        Add(new(clock.Elapsed.TotalSeconds, down ? "keyDown" : "keyUp", Key: new PortableKey(portable, modifiers)));
                    }
                }
            }
            catch { Fail("Запись прервана из-за ошибки обработки клавиатуры."); }
        }
        return CallNextHookEx(keyboardHook, code, message, data);
    }
    private void Add(PortableInputEvent value, bool motion = false)
    {
        if (events.Count + (pending is null ? 0 : 1) >= maximumEvents)
        { Fail("Запись сохранена: достигнут доступный предел размера библиотеки."); return; }
        if (clock.Elapsed.TotalSeconds >= 3600) { Fail("Запись сохранена: достигнут предел одного часа."); return; }
        if (motion)
        {
            pending = value;
            if (value.Time - lastMotion >= 1.0 / 60) { Flush(); lastMotion = value.Time; }
        }
        else { Flush(); events.Add(value); }
    }
    private void Flush()
    {
        if (pending is not null) events.Add(pending);
        pending = null;
    }
    private void Fail(string message)
    {
        if (failed) return;
        failed = true;
        failure(message);
    }
    public ActionStep? Stop()
    {
        Dispose();
        Flush();
        if (events.Count == 0) return null;
        return new ActionStep { Kind = "recording", PortableEvents = events.ToList(), Seconds = Math.Max(events[^1].Time, clock.Elapsed.TotalSeconds) };
    }
    public void Dispose()
    {
        if (mouseHook != IntPtr.Zero) UnhookWindowsHookEx(mouseHook);
        if (keyboardHook != IntPtr.Zero) UnhookWindowsHookEx(keyboardHook);
        mouseHook = keyboardHook = IntPtr.Zero;
    }
}

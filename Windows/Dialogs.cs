using System.Diagnostics;

namespace Click;

internal static class Ui
{
    public static readonly Color Accent = Color.FromArgb(9, 125, 115);
    public static readonly Color Sidebar = Color.FromArgb(238, 242, 240);
    public static Button Button(string text, EventHandler? action = null, bool primary = false)
    {
        var button = new StudioButton { Text = text, AutoSize = true, Padding = new Padding(9, 4, 9, 4), FlatStyle = FlatStyle.Flat,
            BackColor = primary ? Accent : Color.White, ForeColor = primary ? Color.White : Color.FromArgb(36, 44, 42), Cursor = Cursors.Hand };
        button.FlatAppearance.BorderColor = primary ? Accent : Color.FromArgb(215, 222, 219);
        if (action is not null) button.Click += action;
        return button;
    }
    public static Label Text(string text, bool heading = false) => new()
    {
        Text = text, AutoSize = true, MaximumSize = new Size(600, 0), Margin = new Padding(0, 3, 0, 8),
        Font = new Font("Segoe UI", heading ? 15 : 10, heading ? FontStyle.Bold : FontStyle.Regular)
    };
    public static FlowLayoutPanel Column() => new() { Dock = DockStyle.Fill, FlowDirection = FlowDirection.TopDown, WrapContents = false, Padding = new Padding(24), AutoScroll = true };
    public static FlowLayoutPanel Row() => new() { AutoSize = true, FlowDirection = FlowDirection.LeftToRight, WrapContents = false, Margin = new Padding(0, 4, 0, 4) };
    public static void Notice(IWin32Window owner, string message) => MessageBox.Show(owner, message, "Click", MessageBoxButtons.OK, MessageBoxIcon.Information);
    public static NumericUpDown Number(decimal value, decimal min, decimal max, int decimals = 0) => new()
    { Minimum = min, Maximum = max, Value = Math.Clamp(value, min, max), DecimalPlaces = decimals, Increment = decimals > 0 ? 0.05m : 1, Width = 90, Margin = new Padding(7, 0, 7, 0) };
    public static void OpenDeveloper() => Process.Start(new ProcessStartInfo("https://t.me/trust_mor") { UseShellExecute = true });
}

internal class Dialog : Form
{
    public Dialog(string title, int width, int height)
    {
        AutoScaleDimensions = new SizeF(96, 96); AutoScaleMode = AutoScaleMode.Dpi;
        Text = title; ClientSize = new Size(width, height); StartPosition = FormStartPosition.CenterParent;
        FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = false; ShowInTaskbar = false;
        Font = new Font("Segoe UI", 10); BackColor = Color.FromArgb(248, 249, 248);
    }
}
internal sealed class IconPicker : FlowLayoutPanel
{
    public string Selected { get; private set; }
    private readonly Dictionary<string, Button> buttons = [];
    public IconPicker(string selected)
    {
        Selected = selected; Width = 282; Height = 90; WrapContents = true;
        foreach (var (key, value) in ScenarioIcons.All)
        {
            var button = Ui.Button(value.Glyph, (_, _) => { Selected = key; RefreshSelection(); });
            button.AutoSize = false; button.Size = new Size(38, 35); button.Padding = Padding.Empty;
            button.AccessibleName = value.Title; new ToolTip().SetToolTip(button, value.Title);
            buttons[key] = button; Controls.Add(button);
        }
        RefreshSelection();
    }
    public void SelectIcon(string value) { Selected = value; RefreshSelection(); }
    private void RefreshSelection()
    {
        foreach (var (key, button) in buttons) button.BackColor = key == Selected ? Color.FromArgb(216, 238, 232) : Color.White;
    }
}
internal sealed class ScenarioDialog : Dialog
{
    private readonly TextBox name = new() { Width = 290 };
    private readonly IconPicker icons;
    private readonly ListBox templates = new() { Dock = DockStyle.Fill, BorderStyle = BorderStyle.None, ItemHeight = 38, IntegralHeight = false };
    public string ScenarioName => name.Text.Trim();
    public string ScenarioIcon => icons.Selected;
    public ScenarioTemplate Template => (ScenarioTemplate)templates.SelectedItem!;
    public ScenarioDialog(Scenario? scenario = null) : base(scenario is null ? "Новый сценарий" : "Название и значок", scenario is null ? 660 : 400, scenario is null ? 440 : 300)
    {
        icons = new IconPicker(scenario?.DisplayIcon ?? "list");
        var layout = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = scenario is null ? 2 : 1, RowCount = 1 };
        if (scenario is null)
        {
            layout.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 210));
            var left = Ui.Column(); left.Padding = new Padding(14); left.BackColor = Ui.Sidebar;
            left.Controls.Add(Ui.Text("Шаблоны", true));
            templates.Size = new Size(182, 280); templates.Dock = DockStyle.None;
            templates.DisplayMember = "Title";
            templates.Items.AddRange(ScenarioTemplate.Catalog.Cast<object>().ToArray());
            left.Controls.Add(templates); layout.Controls.Add(left);
        }
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        var right = Ui.Column(); right.Padding = new Padding(24);
        var detail = Ui.Text(""); detail.MaximumSize = new Size(350, 0);
        if (scenario is null) right.Controls.Add(detail);
        right.Controls.Add(Ui.Text("Название")); right.Controls.Add(name);
        right.Controls.Add(Ui.Text("Значок")); right.Controls.Add(icons);
        var actions = Ui.Row();
        var cancel = Ui.Button("Отмена", (_, _) => DialogResult = DialogResult.Cancel);
        var save = Ui.Button(scenario is null ? "Создать сценарий" : "Сохранить", (_, _) =>
        {
            if (string.IsNullOrWhiteSpace(name.Text)) { name.Focus(); return; }
            DialogResult = DialogResult.OK;
        }, true);
        actions.Controls.Add(cancel); actions.Controls.Add(save); right.Controls.Add(actions);
        CancelButton = cancel; AcceptButton = save;
        layout.Controls.Add(right); Controls.Add(layout);
        name.Text = scenario?.Name ?? ScenarioTemplate.Catalog[0].Title;
        if (scenario is null)
        {
            string previousName = ScenarioTemplate.Catalog[0].Title;
            templates.SelectedIndexChanged += (_, _) =>
            {
                if (templates.SelectedItem is ScenarioTemplate template)
                {
                    if (name.Text == previousName || string.IsNullOrWhiteSpace(name.Text)) name.Text = template.Title;
                    previousName = template.Title; detail.Text = template.Detail; icons.SelectIcon(template.Icon);
                }
            };
            detail.Text = ScenarioTemplate.Catalog[0].Detail; templates.SelectedIndex = 0;
        }
    }
}

internal sealed class AreaPicker : Form
{
    private Point? origin, end;
    public WorkArea? Selected { get; private set; }
    public AreaPicker()
    {
        FormBorderStyle = FormBorderStyle.None; Bounds = SystemInformation.VirtualScreen; StartPosition = FormStartPosition.Manual;
        BackColor = Color.Black; Opacity = 0.42; TopMost = true; Cursor = Cursors.Cross; ShowInTaskbar = false; KeyPreview = true;
        DoubleBuffered = true;
        KeyDown += (_, e) => { if (e.KeyCode == Keys.Escape) { DialogResult = DialogResult.Cancel; Close(); } };
        MouseDown += (_, e) => { origin = PointToScreen(e.Location); end = origin; Invalidate(); };
        MouseMove += (_, e) => { if (origin is not null) { end = PointToScreen(e.Location); Invalidate(); } };
        MouseUp += (_, e) =>
        {
            if (origin is Point first)
            {
                var last = PointToScreen(e.Location);
                var result = new WorkArea(new(first.X, first.Y), new(last.X, last.Y));
                if (result.Valid) { Selected = result; DialogResult = DialogResult.OK; Close(); }
            }
        };
    }
    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        using var font = new Font("Segoe UI", 15, FontStyle.Bold);
        e.Graphics.DrawString("Выделите рабочую область мышью · Esc — отмена", font, Brushes.White, 60, 35);
        if (origin is Point first && end is Point last)
        {
            var top = PointToClient(new Point(Math.Min(first.X, last.X), Math.Min(first.Y, last.Y)));
            var rectangle = new Rectangle(top, new Size(Math.Abs(last.X - first.X), Math.Abs(last.Y - first.Y)));
            using var brush = new SolidBrush(Color.White);
            e.Graphics.FillRectangle(brush, rectangle);
            using var pen = new Pen(Color.Turquoise, 3);
            e.Graphics.DrawRectangle(pen, rectangle);
        }
    }
}
internal sealed class AreaDialog : Dialog
{
    public WorkArea? Area { get; private set; }
    public AreaDialog(WorkArea? area) : base("Рабочая область", 460, 270)
    {
        Area = area;
        var body = Ui.Column();
        body.Controls.Add(Ui.Text("Рабочая область", true));
        body.Controls.Add(Ui.Text("Выделите прямоугольник на экране. Клики, перемещения и запись будут воспроизводиться в этих границах. Выход за них остановит сценарий."));
        var position = Ui.Text(area?.ToString() ?? "");
        body.Controls.Add(Ui.Button(area is null ? "Выделить область…" : "Выделить заново…", (_, _) =>
        {
            Hide(); Owner?.Hide();
            using var picker = new AreaPicker();
            if (picker.ShowDialog() == DialogResult.OK) { Area = picker.Selected; position.Text = Area!.ToString(); }
            Owner?.Show(); Show(); Activate();
        }));
        body.Controls.Add(position);
        var actions = Ui.Row();
        if (area is not null) actions.Controls.Add(Ui.Button("Убрать ограничение", (_, _) => { Area = null; DialogResult = DialogResult.OK; }));
        actions.Controls.Add(Ui.Button("Отмена", (_, _) => DialogResult = DialogResult.Cancel));
        actions.Controls.Add(Ui.Button("Сохранить", (_, _) => { if (Area?.Valid == true) DialogResult = DialogResult.OK; }, true));
        body.Controls.Add(actions); Controls.Add(body);
    }
}

internal sealed class StepDialog : Dialog
{
    public ActionStep Step { get; }
    private readonly FlowLayoutPanel body = Ui.Column();
    private readonly List<Action> apply = [];
    private bool capturing;
    public StepDialog(ActionStep step, AppPreferences preferences) : base(step.Title, 470, step.Kind == "nudge" ? 640 : 530)
    {
        Step = step.Copy(); KeyPreview = true;
        body.Controls.Add(Ui.Text(Step.Title, true));
        switch (Step.Kind)
        {
            case "move": AddPoint(false); break;
            case "click":
                var styles = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 220 };
                styles.Items.AddRange(["Левый", "Правый", "Двойной"]);
                styles.SelectedIndex = Step.ClickStyle is "right" or "Правый" ? 1 : Step.ClickStyle is "double" or "Двойной" ? 2 : 0;
                body.Controls.Add(styles); apply.Add(() => Step.ClickStyle = new[] { "left", "right", "double" }[styles.SelectedIndex]);
                AddPoint(true); break;
            case "key":
                var capture = Ui.Button(Step.PortableKey is null ? "Записать клавиши…" : InputKeys.Label(Step.PortableKey));
                capture.Click += (_, _) => { capturing = !capturing; capture.Text = capturing ? "Идёт запись…" : Step.PortableKey is null ? "Записать клавиши…" : InputKeys.Label(Step.PortableKey); };
                body.Controls.Add(capture);
                body.Controls.Add(Ui.Text("Можно записать одну клавишу или сочетание с модификаторами."));
                KeyDown += (_, e) =>
                {
                    if (!capturing) return;
                    e.SuppressKeyPress = true;
                    if (new[] { preferences.RecordFunctionKey, preferences.PlayFunctionKey, preferences.StopFunctionKey }.Any(x => e.KeyCode == Keys.F1 + x - 1))
                    { Ui.Notice(this, "Эта клавиша используется для управления Click."); return; }
                    if (InputKeys.Portable(e.KeyCode) is not string key) return;
                    var modifiers = InputKeys.CurrentModifiers();
                    Step.PortableKey = new(key, modifiers); Step.Stroke = null;
                    capture.Text = InputKeys.Label(Step.PortableKey); capturing = false;
                };
                break;
            case "text":
                var text = new TextBox { Multiline = true, Width = 405, Height = 130, Text = Step.Text, ScrollBars = ScrollBars.Vertical };
                body.Controls.Add(text); body.Controls.Add(Ui.Text("Текст будет введён в активное поле.")); apply.Add(() => Step.Text = text.Text);
                break;
            case "wait": AddSeconds("Длительность"); break;
            case "nudge":
                var distance = Ui.Number((decimal)(Step.Distance ?? 1), 1, 500);
                var row = Ui.Row(); row.Controls.Add(Ui.Text("Расстояние")); row.Controls.Add(distance); row.Controls.Add(Ui.Text("пт")); body.Controls.Add(row);
                apply.Add(() => Step.Distance = (double)distance.Value); AddSeconds("До возврата"); break;
        }
        if (Step.Kind is "wait" or "nudge") AddRange("Случайная длительность", Step.RandomSeconds, 0.05m, 60, value => Step.RandomSeconds = value, 2, "с");
        if (Step.Kind == "nudge") AddRange("Случайное расстояние", Step.RandomDistance, 1, 500, value => Step.RandomDistance = value, 0, "точек");
        if (Step.Kind is "move" or "click")
        {
            var enable = new CheckBox { Text = "Случайная точка рядом с целью", AutoSize = true, Checked = Step.RandomRadius is not null };
            var radius = new TrackBar { Minimum = 1, Maximum = 500, Value = (int)(Step.RandomRadius ?? 10), Width = 280, TickStyle = TickStyle.None };
            var value = Ui.Text($"±{radius.Value}"); radius.ValueChanged += (_, _) => value.Text = $"±{radius.Value}";
            var row = Ui.Row(); row.Controls.Add(radius); row.Controls.Add(value); row.Enabled = enable.Checked;
            enable.CheckedChanged += (_, _) => row.Enabled = enable.Checked;
            body.Controls.Add(enable); body.Controls.Add(row);
            body.Controls.Add(Ui.Text("Новое значение при каждом выполнении шага, внутри рабочей области."));
            apply.Add(() => Step.RandomRadius = enable.Checked ? radius.Value : null);
        }
        var actions = Ui.Row();
        var cancel = Ui.Button("Отмена", (_, _) => DialogResult = DialogResult.Cancel);
        var save = Ui.Button("Сохранить", (_, _) =>
        {
            foreach (var action in apply) action();
            try
            {
                new LibraryTransfer { Library = new Library { Scenarios = [new Scenario { Name = "Проверка", Steps = [Step] }] } }.Validate();
                if (!Step.Runnable || capturing) { Ui.Notice(this, "Заполните настройки шага."); return; }
                DialogResult = DialogResult.OK;
            }
            catch (Exception error) { Ui.Notice(this, error.Message); }
        }, true);
        actions.Controls.Add(cancel); actions.Controls.Add(save); body.Controls.Add(actions);
        CancelButton = cancel; AcceptButton = save; Controls.Add(body);
    }
    private void AddSeconds(string label)
    {
        var seconds = Ui.Number((decimal)Step.Seconds, 0.05m, 86400, 2);
        var row = Ui.Row(); row.Controls.Add(Ui.Text(label)); row.Controls.Add(seconds); row.Controls.Add(Ui.Text("с"));
        body.Controls.Add(row); apply.Add(() => Step.Seconds = (double)seconds.Value);
    }
    private void AddPoint(bool optional)
    {
        var usePoint = new CheckBox { Text = "В заданной точке", AutoSize = true, Checked = !optional || Step.Point is not null, Visible = optional };
        var label = Ui.Text(Step.Point is null ? "" : $"X {Step.Point.X}   Y {Step.Point.Y}");
        var choose = Ui.Button("Выбрать точку…");
        choose.Click += async (_, _) =>
        {
            choose.Enabled = false; Hide(); Owner?.Hide();
            await Task.Delay(3000);
            if (IsDisposed) return;
            var point = Cursor.Position; Step.Point = new(point.X, point.Y); label.Text = $"X {point.X}   Y {point.Y}";
            Owner?.Show(); Show(); Activate(); choose.Enabled = true;
        };
        var point = Ui.Row(); point.Controls.Add(choose); point.Controls.Add(label); point.Enabled = usePoint.Checked;
        usePoint.CheckedChanged += (_, _) => point.Enabled = usePoint.Checked;
        if (optional) body.Controls.Add(usePoint);
        body.Controls.Add(point);
        body.Controls.Add(Ui.Text("Окно скроется на 3 секунды. Наведите курсор на нужное место и удерживайте его там."));
        apply.Add(() => { if (optional && !usePoint.Checked) Step.Point = null; });
    }
    private void AddRange(string title, RandomRange? initial, decimal minimum, decimal maximum, Action<RandomRange?> save, int decimals, string unit)
    {
        var enabled = new CheckBox { Text = title, AutoSize = true, Checked = initial is not null };
        var panel = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, WrapContents = false, AutoSize = true, Enabled = enabled.Checked };
        var low = Ui.Number((decimal)(initial?.Lower ?? (double)minimum), minimum, 86400, decimals);
        var high = Ui.Number((decimal)(initial?.Upper ?? (decimals > 0 ? 2 : 10)), minimum, 86400, decimals);
        if (decimals == 0) { low.Maximum = maximum; high.Maximum = maximum; }
        void AddBound(string name, NumericUpDown field)
        {
            var row = Ui.Row(); row.Controls.Add(Ui.Text(name));
            var slider = new TrackBar { Minimum = 1, Maximum = (int)(maximum * (decimals > 0 ? 20 : 1)), Value = Math.Clamp((int)(field.Value * (decimals > 0 ? 20 : 1)), 1, (int)(maximum * (decimals > 0 ? 20 : 1))), Width = 235, TickStyle = TickStyle.None };
            slider.ValueChanged += (_, _) => field.Value = Math.Clamp(slider.Value / (decimals > 0 ? 20m : 1m), field.Minimum, field.Maximum);
            field.ValueChanged += (_, _) => slider.Value = Math.Clamp((int)(field.Value * (decimals > 0 ? 20 : 1)), slider.Minimum, slider.Maximum);
            row.Controls.Add(slider); row.Controls.Add(field); row.Controls.Add(Ui.Text(unit)); panel.Controls.Add(row);
        }
        AddBound("От", low); AddBound("До", high);
        enabled.CheckedChanged += (_, _) => panel.Enabled = enabled.Checked;
        body.Controls.Add(enabled); body.Controls.Add(panel);
        apply.Add(() => save(enabled.Checked ? new RandomRange((double)low.Value, (double)high.Value) : null));
    }
}

internal sealed class SettingsDialog : Dialog
{
    public AppPreferences Preferences { get; }
    public string? RequestedAction { get; private set; }
    public SettingsDialog(AppPreferences preferences) : base("Настройки", 580, 600)
    {
        Preferences = preferences.Copy();
        var body = Ui.Column(); body.Controls.Add(Ui.Text("Настройки", true));
        body.Controls.Add(Ui.Text("Запуск", true));
        AddDelay("До воспроизведения", Preferences.LaunchDelay, value => Preferences.LaunchDelay = value);
        AddDelay("До записи", Preferences.RecordingDelay, value => Preferences.RecordingDelay = value);
        body.Controls.Add(Ui.Text("Горячие клавиши", true));
        AddKey("Запись", Preferences.RecordFunctionKey, value => Preferences.RecordFunctionKey = value);
        AddKey("Запуск", Preferences.PlayFunctionKey, value => Preferences.PlayFunctionKey = value);
        AddKey("Остановка", Preferences.StopFunctionKey, value => Preferences.StopFunctionKey = value);
        body.Controls.Add(Ui.Text("Дополнительная остановка — Ctrl+Alt+Win+K."));
        body.Controls.Add(Ui.Text("Внешний вид", true));
        var appearance = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 230 };
        appearance.Items.AddRange(["Системное", "Светлое", "Тёмное"]);
        appearance.SelectedIndex = Array.IndexOf(new[] { "system", "light", "dark" }, Preferences.Appearance);
        appearance.SelectedIndexChanged += (_, _) => Preferences.Appearance = new[] { "system", "light", "dark" }[appearance.SelectedIndex];
        body.Controls.Add(appearance);
        body.Controls.Add(Ui.Text("Сценарии", true));
        var transfers = Ui.Row();
        transfers.Controls.Add(Ui.Button("Импортировать…", (_, _) => Action("import")));
        transfers.Controls.Add(Ui.Button("Экспортировать…", (_, _) => Action("export"))); body.Controls.Add(transfers);
        var help = Ui.Row();
        help.Controls.Add(Ui.Button("Начальная настройка…", (_, _) => Action("onboarding")));
        help.Controls.Add(Ui.Button("О Click", (_, _) => Action("about"))); body.Controls.Add(help);
        body.Controls.Add(Ui.Button("Готово", (_, _) =>
        {
            try { Preferences.Validate(); DialogResult = DialogResult.OK; }
            catch (Exception error) { Ui.Notice(this, error.Message); }
        }, true));
        Controls.Add(body);
        void Action(string action)
        {
            try { Preferences.Validate(); RequestedAction = action; DialogResult = DialogResult.OK; }
            catch (Exception error) { Ui.Notice(this, error.Message); }
        }
        void AddDelay(string label, double initial, Action<double> set)
        {
            var row = Ui.Row(); row.Controls.Add(Ui.Text(label));
            var value = Ui.Number((decimal)initial, 0, 30, 1);
            value.ValueChanged += (_, _) => set((double)value.Value);
            row.Controls.Add(value); row.Controls.Add(Ui.Text("с")); body.Controls.Add(row);
        }
        void AddKey(string label, int initial, Action<int> set)
        {
            var row = Ui.Row(); row.Controls.Add(Ui.Text(label));
            var key = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 90 };
            key.Items.AddRange(Enumerable.Range(1, 12).Select(x => (object)$"F{x}").ToArray());
            key.SelectedIndex = initial - 1; key.SelectedIndexChanged += (_, _) => set(key.SelectedIndex + 1);
            row.Controls.Add(key); body.Controls.Add(row);
        }
    }
}
internal sealed class OnboardingDialog : Dialog
{
    public OnboardingDialog(AppPreferences preferences) : base("Начальная настройка", 570, 420)
    {
        var body = Ui.Column(); body.Controls.Add(Ui.Text("Настройте Click", true));
        body.Controls.Add(Ui.Text("Создайте сценарий из шаблона или запишите свои действия."));
        body.Controls.Add(Ui.Text("Управление мышью и клавиатурой", true));
        body.Controls.Add(Ui.Text("Сценарии выполняются с обычными правами пользователя. Защищённые окна Windows и приложения с повышенными правами могут отклонять ввод."));
        body.Controls.Add(Ui.Text("Запись действий", true));
        body.Controls.Add(Ui.Text("Мышь и клавиатура записываются после обратного отсчёта. Видимый красный индикатор в строке состояния показывает, когда идёт запись."));
        body.Controls.Add(Ui.Text($"F{preferences.RecordFunctionKey} — запись · F{preferences.PlayFunctionKey} — запуск · F{preferences.StopFunctionKey} — стоп"));
        body.Controls.Add(Ui.Text("Клавиши и задержки меняются в настройках. Перед запуском выделите рабочую область, если нужно ограничить действия."));
        body.Controls.Add(Ui.Button("Готово", (_, _) => DialogResult = DialogResult.OK, true)); Controls.Add(body);
    }
}
internal sealed class AboutDialog : Dialog
{
    public AboutDialog() : base("О Click", 380, 330)
    {
        var body = Ui.Column(); body.Controls.Add(Ui.Text("Click", true));
        body.Controls.Add(Ui.Text("Версия 1.3.0")); body.Controls.Add(Ui.Text("Сценарии мыши и клавиатуры для Windows."));
        body.Controls.Add(Ui.Text("Сценарии и записи сохраняются на этом компьютере."));
        var author = new LinkLabel { Text = "Разработчик @trust_mor", AutoSize = true, LinkColor = Ui.Accent };
        author.LinkClicked += (_, _) => Ui.OpenDeveloper(); body.Controls.Add(author);
        body.Controls.Add(Ui.Button("Закрыть", (_, _) => DialogResult = DialogResult.OK)); Controls.Add(body);
    }
}

internal sealed class ImportDialog : Dialog
{
    public bool Replace { get; private set; }
    public ImportDialog(LibraryTransfer incoming) : base("Импорт сценариев", 540, 360)
    {
        var body = Ui.Column(); body.Controls.Add(Ui.Text("Импорт сценариев", true));
        body.Controls.Add(Ui.Text($"Сценариев в файле — {incoming.Library.Scenarios.Count}."));
        if (incoming.Library.Scenarios.Any(x => x.Steps.Any(s => s.Kind == "recording")))
            body.Controls.Add(Ui.Text("В файле есть записи мыши и клавиатуры."));
        foreach (var warning in incoming.Warnings()) body.Controls.Add(Ui.Text(warning));
        body.Controls.Add(Ui.Text("Добавление сохранит текущие сценарии. Замена полностью обновит библиотеку содержимым файла."));
        var actions = Ui.Row();
        actions.Controls.Add(Ui.Button("Заменить библиотеку…", (_, _) =>
        {
            if (MessageBox.Show(this, "Заменить текущую библиотеку?", "Click", MessageBoxButtons.OKCancel, MessageBoxIcon.Warning) == DialogResult.OK)
            { Replace = true; DialogResult = DialogResult.OK; }
        }));
        actions.Controls.Add(Ui.Button("Отмена", (_, _) => DialogResult = DialogResult.Cancel));
        actions.Controls.Add(Ui.Button("Добавить", (_, _) => DialogResult = DialogResult.OK, true));
        body.Controls.Add(actions); Controls.Add(body);
    }
}

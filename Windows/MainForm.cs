using System.Drawing.Drawing2D;
using System.Text.Json;
using Microsoft.Win32;

namespace Click;

internal sealed class MainForm : Form
{
    private LibraryTransfer document;
    private readonly string folder, libraryPath;
    private readonly string? screenshots;
    private readonly Panel sidebar = new() { Dock = DockStyle.Fill };
    private readonly ListBox scenarios = new() { Dock = DockStyle.Fill, BorderStyle = BorderStyle.None, DrawMode = DrawMode.OwnerDrawFixed, ItemHeight = 38, IntegralHeight = false };
    private readonly FlowLayoutPanel cards = new() { Dock = DockStyle.Fill, FlowDirection = FlowDirection.TopDown, WrapContents = false, AutoScroll = true, AllowDrop = true };
    private readonly Panel headerIcon = new() { Dock = DockStyle.Fill };
    private readonly Label heading = new() { AutoSize = true, Font = new Font("Segoe UI Semibold", 19.5f) };
    private readonly Label areaLabel = new() { AutoSize = true };
    private readonly Label status = new() { AutoSize = true, Text = "Готово к запуску", Font = new Font("Segoe UI", 9, FontStyle.Bold) };
    private readonly Label shortcuts = new() { AutoSize = true, ForeColor = Color.DimGray, Font = new Font("Segoe UI", 9) };
    private readonly ComboBox loopMode = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 165 };
    private readonly NumericUpDown repetitions = Ui.Number(3, 1, 9999);
    private readonly Button start = Ui.Button("▶  Запустить", primary: true);
    private readonly Button record = Ui.Button("●");
    private readonly Button addStep = Ui.Button("+  Добавить шаг");
    private readonly Button chooseArea = Ui.Button("Задать…");
    private readonly Button details = Ui.Button("···");
    private readonly Button create = Ui.Button("+");
    private readonly Button settings = Ui.Button("⚙  Настройки");
    private readonly Button more = Ui.Button("···");
    private readonly NotifyIcon tray = new() { Text = "Click", Icon = SystemIcons.Application };
    private readonly System.Windows.Forms.Timer recordingTimer = new() { Interval = 500 };
    private GlobalHotKeys? hotkeys;
    private CancellationTokenSource? active;
    private Recorder? recorder;
    private bool recording, ready, refreshing, closeWhenDone;
    private bool saveEnabled = true;
    private int editing;
    private string? hotkeyWarning;
    private bool Busy => active is not null;
    private Scenario? Current => document.Library.Scenarios.FirstOrDefault(x => x.Id == document.Library.Selected);

    public MainForm(string folder, string? screenshots = null)
    {
        this.folder = folder; this.screenshots = screenshots;
        libraryPath = Path.Combine(folder, "Library.click.json");
        document = ReadDocument();
        AutoScaleDimensions = new SizeF(96, 96); AutoScaleMode = AutoScaleMode.Dpi;
        Text = "Click"; ClientSize = new Size(860, 590); MinimumSize = new Size(816, 599);
        StartPosition = FormStartPosition.CenterScreen; Font = new Font("Segoe UI", 10);
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath) ?? SystemIcons.Application;
        tray.Icon = Icon;
        BuildLayout();
        RefreshWorkspace();
        Shown += (_, _) =>
        {
            if (screenshots is not null) { BeginInvoke(() => CaptureUi(screenshots)); return; }
            hotkeys = new GlobalHotKeys(Handle);
            ConfigureHotkeys(document.Preferences);
            if (!File.Exists(Path.Combine(folder, "Onboarding.completed"))) ShowOnboarding();
        };
        recordingTimer.Tick += (_, _) =>
        {
            if (recording && recorder is not null)
            {
                SetStatus($"Идёт запись · {recorder.Count} событий");
                if (recorder.DurationSeconds >= 3600) { Stop(); Ui.Notice(this, "Запись сохранена: достигнут предел одного часа."); }
            }
        };
        FormClosing += (_, e) =>
        {
            if (Busy) { e.Cancel = true; closeWhenDone = true; Stop(); return; }
            hotkeys?.Dispose(); tray.Visible = false; tray.Dispose(); recordingTimer.Dispose();
        };
    }

    private LibraryTransfer ReadDocument()
    {
        if (!File.Exists(libraryPath))
        {
            var initial = new LibraryTransfer();
            initial.Library.Scenarios = ScenarioTemplate.Catalog.Where(x => x.Id is "mouse-movement" or "auto-click").Select(x => x.Make(x.Title, x.Icon)).ToList();
            initial.Library.Selected = initial.Library.Scenarios.FirstOrDefault()?.Id;
            return initial;
        }
        try { return JsonData.Decode(JsonData.Read(libraryPath)); }
        catch (Exception error)
        {
            try { File.Copy(libraryPath, Path.Combine(folder, $"Library.recovered-{Guid.NewGuid():N}.json")); }
            catch { saveEnabled = false; }
            MessageBox.Show($"Не удалось прочитать библиотеку. {error.Message}\n{(saveEnabled ? "Сохранена резервная копия исходного файла." : "Сохранение отключено, чтобы защитить исходный файл.")}", "Click");
            return new LibraryTransfer();
        }
    }

    private void BuildLayout()
    {
        var root = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 1, Margin = Padding.Empty };
        root.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 190));
        root.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        var left = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 4, Padding = new Padding(12, 18, 12, 12) };
        left.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
        left.RowStyles.Add(new RowStyle(SizeType.Absolute, 65)); left.RowStyles.Add(new RowStyle(SizeType.Absolute, 40));
        left.RowStyles.Add(new RowStyle(SizeType.Percent, 100)); left.RowStyles.Add(new RowStyle(SizeType.Absolute, 50));
        var logo = Ui.Row(); logo.Controls.Add(new PictureBox { Image = Icon!.ToBitmap(), Width = 36, Height = 36, SizeMode = PictureBoxSizeMode.Zoom });
        logo.Controls.Add(new Label { Text = "Click", AutoSize = true, Font = new Font("Segoe UI", 20, FontStyle.Bold), Margin = new Padding(7, 0, 0, 0) }); left.Controls.Add(logo);
        var labelRow = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2 };
        labelRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100)); labelRow.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 35));
        create.AutoSize = false; create.Dock = DockStyle.Fill; create.Padding = Padding.Empty; create.Margin = new Padding(1,0,1,6);
        labelRow.Controls.Add(Ui.Text("Сценарии")); labelRow.Controls.Add(create); left.Controls.Add(labelRow);
        left.Controls.Add(scenarios);
        var footer = new FlowLayoutPanel { Dock = DockStyle.Fill, FlowDirection = FlowDirection.LeftToRight, WrapContents = false };
        settings.Text = "⚙ Настройки"; more.Text = "•••"; more.AutoSize = false; more.Size = new Size(34, 32); settings.Padding = new Padding(3);
        footer.Controls.Add(settings); footer.Controls.Add(more); left.Controls.Add(footer); sidebar.Controls.Add(left); root.Controls.Add(sidebar);
        scenarios.DrawItem += DrawScenario;
        scenarios.SelectedIndexChanged += (_, _) =>
        {
            if (refreshing || Busy || scenarios.SelectedIndex < 0) return;
            Guid id = document.Library.Scenarios[scenarios.SelectedIndex].Id;
            Commit(next => next.Library.Selected = id);
        };
        create.Click += (_, _) => NewScenario();
        settings.Click += (_, _) => ShowSettings();
        more.Click += (_, _) =>
        {
            var menu = new ContextMenuStrip();
            menu.Items.Add("Импортировать…", null, (_, _) => Import());
            menu.Items.Add("Экспортировать…", null, (_, _) => Export());
            menu.Items.Add("Начальная настройка…", null, (_, _) => ShowOnboarding());
            menu.Items.Add("О Click", null, (_, _) => ShowDialogSafely(new AboutDialog()));
            menu.Show(more, new Point(0, more.Height));
        };

        var body = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 6, Padding = new Padding(26, 22, 26, 0) };
        body.RowStyles.Add(new RowStyle(SizeType.Absolute, 80)); body.RowStyles.Add(new RowStyle(SizeType.Absolute, 40));
        body.RowStyles.Add(new RowStyle(SizeType.Percent, 100)); body.RowStyles.Add(new RowStyle(SizeType.Absolute, 40));
        body.RowStyles.Add(new RowStyle(SizeType.Absolute, 50)); body.RowStyles.Add(new RowStyle(SizeType.Absolute, 72));
        var header = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 3 };
        header.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 40));
        header.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100)); header.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 40));
        headerIcon.Paint += (_,e) => StudioSymbols.Draw(e.Graphics,Current?.DisplayIcon ?? "list",new RectangleF(0,8,26,26),Ui.Accent);
        heading.Margin = new Padding(0,6,0,0); details.Text = "•••"; details.AutoSize = false; details.Size = new Size(32,32);
        header.Controls.Add(headerIcon); header.Controls.Add(heading); header.Controls.Add(details); body.Controls.Add(header);
        details.Click += (_, _) =>
        {
            var menu = new ContextMenuStrip();
            menu.Items.Add("Название и значок…", null, (_, _) => EditScenario());
            menu.Items.Add("Удалить сценарий…", null, (_, _) => DeleteScenario());
            menu.Show(details, new Point(0, details.Height));
        };
        var sequenceHeader = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2 };
        sequenceHeader.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100)); sequenceHeader.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 175));
        sequenceHeader.Controls.Add(new Label { Text = "Последовательность", Font = new Font(Font, FontStyle.Bold), AutoSize = true, Margin = new Padding(0, 8, 0, 0) });
        sequenceHeader.Controls.Add(addStep); body.Controls.Add(sequenceHeader);
        addStep.Click += (_, _) =>
        {
            var menu = new ContextMenuStrip();
            foreach (var (kind, title) in ActionStep.Titles.Where(x => x.Key != "recording"))
                menu.Items.Add(title, null, (_, _) => EditStep(new ActionStep { Kind = kind }));
            menu.Show(addStep, new Point(0, addStep.Height));
        };
        cards.Resize += (_, _) => ResizeCards();
        cards.DragEnter += (_, e) => { if (!Busy && e.Data?.GetDataPresent("Click.Step") == true) e.Effect = DragDropEffects.Move; };
        cards.DragOver += (_, e) => { if (!Busy && e.Data?.GetDataPresent("Click.Step") == true) e.Effect = DragDropEffects.Move; };
        cards.DragDrop += DropStep;
        body.Controls.Add(cards);
        var areaRow = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2 };
        areaRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100)); areaRow.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 110));
        areaRow.Controls.Add(areaLabel); areaRow.Controls.Add(chooseArea); body.Controls.Add(areaRow);
        chooseArea.Click += (_, _) =>
        {
            if (Current is not Scenario scenario) return;
            using var dialog = new AreaDialog(scenario.Area);
            if (ShowDialogSafely(dialog) == DialogResult.OK) Commit(next => Find(next, scenario.Id).Area = dialog.Area);
        };
        var loops = Ui.Row(); loops.Dock = DockStyle.Fill;
        loops.Controls.Add(new Label { Text = "Повтор", AutoSize = true, Margin = new Padding(0, 7, 10, 0), Font = new Font(Font, FontStyle.Bold) });
        loopMode.Items.AddRange(["Один раз", "Несколько раз", "До остановки"]);
        loops.Controls.Add(loopMode); loops.Controls.Add(repetitions); body.Controls.Add(loops);
        loopMode.SelectedIndexChanged += (_, _) =>
        {
            if (!refreshing && Current is Scenario scenario)
                Commit(next => Find(next, scenario.Id).Mode = new[] { "once", "count", "forever" }[loopMode.SelectedIndex]);
        };
        repetitions.ValueChanged += (_, _) =>
        {
            if (!refreshing && Current is Scenario scenario) Commit(next => Find(next, scenario.Id).Repetitions = (int)repetitions.Value);
        };
        var transport = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 3, Padding = new Padding(0, 12, 0, 12) };
        transport.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100)); transport.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 48)); transport.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 135));
        var statusPanel = new FlowLayoutPanel { Dock = DockStyle.Fill, FlowDirection = FlowDirection.TopDown, WrapContents = false };
        statusPanel.Controls.Add(status); statusPanel.Controls.Add(shortcuts); transport.Controls.Add(statusPanel); transport.Controls.Add(record); transport.Controls.Add(start);
        body.Controls.Add(transport); root.Controls.Add(body); Controls.Add(root);
        NormalizeRows(root);
        record.AccessibleName = "Записать действия"; record.Click += (_, _) => StartRecording();
        start.Click += (_, _) => { if (Busy) Stop(); else StartPlayback(); };
        var trayMenu = new ContextMenuStrip(); trayMenu.Items.Add("Остановить", null, (_, _) => Stop());
        tray.ContextMenuStrip = trayMenu; tray.DoubleClick += (_, _) => { Show(); Activate(); };
    }

    private static void NormalizeRows(Control control)
    {
        if (control is TableLayoutPanel table && table.RowCount <= 1)
        { table.RowCount = 1; table.RowStyles.Clear(); table.RowStyles.Add(new RowStyle(SizeType.Percent,100)); }
        foreach(Control child in control.Controls) NormalizeRows(child);
    }

    private static Scenario Find(LibraryTransfer next, Guid id) => next.Library.Scenarios.First(x => x.Id == id);
    private bool Commit(Action<LibraryTransfer> change)
    {
        if (Busy) return false;
        try
        {
            if (!saveEnabled) throw new IOException("Сохранение отключено. Сначала сохраните исходный файл библиотеки в другом месте.");
            var next = JsonData.Decode(JsonSerializer.SerializeToUtf8Bytes(document, JsonData.Options));
            change(next);
            next.Validate();
            Save(next);
            document = next;
            RefreshWorkspace();
            return true;
        }
        catch (Exception error) { Ui.Notice(this, error.Message); return false; }
    }
    private void Save(LibraryTransfer value)
    {
        value.Validate();
        byte[] data = JsonSerializer.SerializeToUtf8Bytes(value, JsonData.Options);
        JsonData.AtomicWrite(libraryPath, data, true);
    }
    private void RefreshWorkspace()
    {
        refreshing = true;
        scenarios.BeginUpdate(); scenarios.Items.Clear();
        foreach (var item in document.Library.Scenarios) scenarios.Items.Add(item.Name);
        scenarios.SelectedIndex = document.Library.Scenarios.FindIndex(x => x.Id == document.Library.Selected);
        scenarios.EndUpdate();
        var scenario = Current;
        heading.Text = scenario?.Name ?? "Создайте первый сценарий"; headerIcon.Invalidate();
        areaLabel.Text = scenario?.Area?.ToString() ?? "▱  Рабочая область";
        chooseArea.Text = scenario?.Area is null ? "Задать…" : "Изменить…";
        loopMode.SelectedIndex = scenario?.Mode switch { "count" or "Несколько раз" => 1, "forever" or "До остановки" => 2, _ => 0 };
        repetitions.Value = scenario?.Repetitions ?? 3; repetitions.Visible = loopMode.SelectedIndex == 1;
        cards.SuspendLayout(); cards.Controls.Clear();
        if (scenario is not null)
        {
            for (int i = 0; i < scenario.Steps.Count; i++) cards.Controls.Add(MakeCard(scenario.Steps[i], i));
            if (scenario.Steps.Count == 0) cards.Controls.Add(new Label { Text = "Добавьте первый шаг", AutoSize = true, ForeColor = Color.DimGray, Margin = new Padding(15, 25, 0, 0) });
        }
        cards.ResumeLayout(); ResizeCards();
        shortcuts.Text = $"F{document.Preferences.RecordFunctionKey} — запись · F{document.Preferences.PlayFunctionKey} — запуск · F{document.Preferences.StopFunctionKey} — стоп";
        refreshing = false;
        ApplyTheme(); SetBusyControls();
    }
    private Control MakeCard(ActionStep step, int index)
    {
        var card = new Card { Height = 68, Margin = new Padding(0, 3, 0, 5), Tag = step.Id,
            StepTitle = step.Title, StepSummary = step.Summary, Number = index + 1,
            Symbol = step.Kind switch { "nudge" or "move" => "mouse", "click" => "click", "key" => "keyboard", "text" => "text", "wait" => "clock", _ => "record" },
            Tint = step.Kind == "wait" ? Color.FromArgb(174,112,38) : step.Kind is "key" or "text" or "recording" ? Color.FromArgb(120,92,181) : Ui.Accent };
        Point dragStart = Point.Empty;
        card.MouseDown += (_, e) => { if(e.X < 65) dragStart=e.Location; };
        card.MouseMove += (_, e) =>
        {
            card.Cursor = e.X < 65 ? Cursors.SizeAll : Cursors.Default;
            if(!Busy && e.Button == MouseButtons.Left && dragStart != Point.Empty && Math.Abs(e.X-dragStart.X)+Math.Abs(e.Y-dragStart.Y)>5)
            { dragStart=Point.Empty; card.DoDragDrop(new DataObject("Click.Step",step.Id.ToString()),DragDropEffects.Move); }
        };
        card.MouseUp += (_, _) => dragStart=Point.Empty;
        card.DoubleClick += (_,_)=> { if(!Busy && step.Kind != "recording") EditStep(step); };
        var menuButton = Ui.Button("•••"); menuButton.Padding = Padding.Empty; menuButton.AutoSize = false; menuButton.Size = new Size(30,30);
        card.Resize += (_,_) => menuButton.Location = new Point(card.Width-42,19);
        menuButton.Click += (_, _) =>
        {
            var menu = new ContextMenuStrip();
            if (step.Kind != "recording") menu.Items.Add("Изменить…", null, (_, _) => EditStep(step));
            menu.Items.Add("Переместить выше", null, (_, _) => MoveStep(step.Id, Math.Max(0, index - 1))).Enabled = index > 0;
            menu.Items.Add("Переместить ниже", null, (_, _) => MoveStep(step.Id, index + 2)).Enabled = Current is Scenario s && index + 1 < s.Steps.Count;
            menu.Items.Add("Удалить шаг", null, (_, _) => { if (Current is Scenario scenario) Commit(next => Find(next, scenario.Id).Steps.RemoveAll(x => x.Id == step.Id)); });
            menu.Show(menuButton, new Point(0, menuButton.Height));
        };
        card.Controls.Add(menuButton); return card;
    }
    private void ResizeCards()
    {
        foreach (Control card in cards.Controls) if (card is Card) card.Width = Math.Max(200, cards.ClientSize.Width - SystemInformation.VerticalScrollBarWidth - 3);
    }
    private void DropStep(object? sender, DragEventArgs e)
    {
        if (Busy || Current is null || !Guid.TryParse(e.Data?.GetData("Click.Step") as string, out Guid id)) return;
        Point local = cards.PointToClient(new Point(e.X, e.Y));
        int destination = Current.Steps.Count;
        for (int i = 0; i < cards.Controls.Count; i++)
            if (cards.Controls[i] is Card card && local.Y < card.Bottom)
            { destination = i + (local.Y > card.Top + card.Height / 2 ? 1 : 0); break; }
        MoveStep(id, destination);
    }
    private void MoveStep(Guid id, int destination)
    {
        if (Current is not Scenario scenario) return;
        Commit(next =>
        {
            var list = Find(next, scenario.Id).Steps; int from = list.FindIndex(x => x.Id == id);
            if (from < 0) return;
            var step = list[from]; list.RemoveAt(from);
            if (from < destination) destination--;
            list.Insert(Math.Clamp(destination, 0, list.Count), step);
        });
    }
    private void DrawScenario(object? sender, DrawItemEventArgs e)
    {
        if (e.Index < 0 || e.Index >= document.Library.Scenarios.Count) return;
        var scenario = document.Library.Scenarios[e.Index];
        bool selected = (e.State & DrawItemState.Selected) != 0;
        using(var surface = new SolidBrush(sidebar.BackColor)) e.Graphics.FillRectangle(surface, e.Bounds); e.Graphics.SmoothingMode=SmoothingMode.AntiAlias;
        if(selected) { using var shape=Shapes.Rounded(new RectangleF(e.Bounds.X+1,e.Bounds.Y+2,e.Bounds.Width-3,e.Bounds.Height-4),7); using var fill=new SolidBrush(Color.FromArgb(216,238,232)); e.Graphics.FillPath(fill,shape); }
        var foreground=selected?Ui.Accent:scenarios.ForeColor;
        StudioSymbols.Draw(e.Graphics,scenario.DisplayIcon,new RectangleF(e.Bounds.Left+9,e.Bounds.Top+11,16,16),foreground);
        using var label=new Font(selected?"Segoe UI Semibold":"Segoe UI",9.75f);
        TextRenderer.DrawText(e.Graphics,scenario.Name,label,new Rectangle(e.Bounds.Left+34,e.Bounds.Top+4,e.Bounds.Width-39,e.Bounds.Height-8),foreground,TextFormatFlags.VerticalCenter|TextFormatFlags.SingleLine|TextFormatFlags.EndEllipsis);

    }

    private DialogResult ShowDialogSafely(Form dialog)
    {
        editing++;
        try { return dialog.ShowDialog(this); }
        finally { editing--; }
    }
    private void NewScenario()
    {
        if (Busy) return;
        using var dialog = new ScenarioDialog();
        if (ShowDialogSafely(dialog) != DialogResult.OK) return;
        var scenario = dialog.Template.Make(dialog.ScenarioName, dialog.ScenarioIcon);
        Commit(next => { next.Library.Scenarios.Add(scenario); next.Library.Selected = scenario.Id; });
    }
    private void EditScenario()
    {
        if (Current is not Scenario scenario || Busy) return;
        using var dialog = new ScenarioDialog(scenario);
        if (ShowDialogSafely(dialog) == DialogResult.OK) Commit(next => { var item = Find(next, scenario.Id); item.Name = dialog.ScenarioName; item.Icon = dialog.ScenarioIcon; });
    }
    private void DeleteScenario()
    {
        if (Current is not Scenario scenario || Busy) return;
        if (MessageBox.Show(this, $"Удалить сценарий «{scenario.Name}»?", "Click", MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return;
        Commit(next => { next.Library.Scenarios.RemoveAll(x => x.Id == scenario.Id); next.Library.Selected = next.Library.Scenarios.FirstOrDefault()?.Id; });
    }
    private void EditStep(ActionStep step)
    {
        if (Current is not Scenario scenario || Busy) return;
        using var dialog = new StepDialog(step, document.Preferences);
        if (ShowDialogSafely(dialog) == DialogResult.OK) Commit(next =>
        {
            var list = Find(next, scenario.Id).Steps; int index = list.FindIndex(x => x.Id == step.Id);
            if (index >= 0) list[index] = dialog.Step; else list.Add(dialog.Step);
        });
    }
    private void ShowSettings()
    {
        if (Busy) return;
        using var dialog = new SettingsDialog(document.Preferences);
        if (ShowDialogSafely(dialog) != DialogResult.OK) return;
        var old = document.Preferences;
        ConfigureHotkeys(dialog.Preferences);
        if (!ready && screenshots is null) { ConfigureHotkeys(old); return; }
        if (!Commit(next => next.Preferences = dialog.Preferences)) { ConfigureHotkeys(old); return; }
        switch (dialog.RequestedAction)
        {
            case "import": Import(); break;
            case "export": Export(); break;
            case "onboarding": ShowOnboarding(); break;
            case "about": ShowDialogSafely(new AboutDialog()); break;
        }
    }
    private void ShowOnboarding()
    {
        if (Busy) return;
        using var dialog = new OnboardingDialog(document.Preferences);
        if (ShowDialogSafely(dialog) == DialogResult.OK)
        {
            try { Directory.CreateDirectory(folder); JsonData.AtomicWrite(Path.Combine(folder, "Onboarding.completed"), [1], false); }
            catch (Exception error) { Ui.Notice(this, error.Message); }
        }
    }
    private void Export()
    {
        if (Busy) return;
        using var picker = new SaveFileDialog { Filter = "Библиотека Click (*.click.json)|*.click.json", FileName = "Click-library.click.json", AddExtension = true };
        editing++;
        try
        {
            if (picker.ShowDialog(this) != DialogResult.OK) return;
            var text = "Экспорт включает сценарии и записи действий. В них может содержаться введённый текст.";
            if (MessageBox.Show(this, text, "Экспорт Click", MessageBoxButtons.OKCancel, MessageBoxIcon.Information) != DialogResult.OK) return;
            document.Validate();
            JsonData.AtomicWrite(picker.FileName, JsonSerializer.SerializeToUtf8Bytes(document, JsonData.Options), false);
            SetStatus("Экспорт завершён");
        }
        catch (Exception error) { Ui.Notice(this, error.Message); }
        finally { editing--; }
    }
    private void Import()
    {
        if (Busy) return;
        using var picker = new OpenFileDialog { Filter = "Библиотека Click (*.click.json;*.json)|*.click.json;*.json", CheckFileExists = true };
        editing++;
        try
        {
            if (picker.ShowDialog(this) != DialogResult.OK) return;
            var incoming = JsonData.Decode(JsonData.Read(picker.FileName));
            using var preview = new ImportDialog(incoming);
            if (preview.ShowDialog(this) != DialogResult.OK) return;
            var oldPreferences = document.Preferences;
            ConfigureHotkeys(incoming.Preferences);
            if (!ready && screenshots is null) { ConfigureHotkeys(oldPreferences); return; }
            bool saved = Commit(next =>
            {
                next.Preferences = incoming.Preferences;
                if (preview.Replace)
                {
                    next.Library = incoming.Library;
                    next.SourcePlatform = incoming.SourcePlatform;
                }
                else
                {
                    foreach (var item in incoming.Library.Scenarios)
                    {
                        var copy = JsonSerializer.Deserialize<Scenario>(JsonSerializer.Serialize(item, JsonData.Options), JsonData.Options)!;
                        copy.Id = Guid.NewGuid(); copy.Steps.ForEach(x => x.Id = Guid.NewGuid());
                        next.Library.Scenarios.Add(copy); next.Library.Selected = copy.Id;
                    }
                    if (incoming.SourcePlatform == "macos") next.SourcePlatform = "macos";
                }
            });
            if (!saved) ConfigureHotkeys(oldPreferences); else SetStatus("Импорт завершён");
        }
        catch (Exception error) { Ui.Notice(this, error.Message); }
        finally { editing--; }
    }

    private void ConfigureHotkeys(AppPreferences preferences)
    {
        if (screenshots is not null) { ready = true; return; }
        try
        {
            hotkeyWarning = string.Join("\n", hotkeys!.Install(preferences)); ready = true;
            if (hotkeyWarning.Length > 0) SetStatus("Некоторые горячие клавиши заняты");
        }
        catch (Exception error) { ready = false; hotkeyWarning = error.Message; Ui.Notice(this, error.Message); }
        SetBusyControls();
    }
    protected override void WndProc(ref Message message)
    {
        base.WndProc(ref message);
        if (message.Msg != 0x0312) return;
        int command = message.WParam.ToInt32();
        if (command is 3 or 4) { Stop(); return; }
        if (editing > 0) return;
        switch (message.WParam.ToInt32())
        {
            case 1: if (recording) Stop(); else StartRecording(); break;
            case 2: StartPlayback(); break;
            case 3 or 4: Stop(); break;
        }
    }
    private async void StartPlayback()
    {
        if (Busy || editing > 0 || !ready || Current is not Scenario scenario || !scenario.Runnable) return;
        var cancellation = new CancellationTokenSource(); active = cancellation;
        SetBusyControls(); tray.Visible = true; Hide();
        try
        {
            await Countdown(document.Preferences.LaunchDelay, "Старт", cancellation.Token);
            await new Playback().Run(scenario, (cycle, index) => SetStatus($"Цикл {cycle} · Шаг {index + 1} из {scenario.Steps.Count}"), cancellation.Token);
            if (ReferenceEquals(active, cancellation)) Finish("Сценарий завершён");
        }
        catch (OperationCanceledException) { if (ReferenceEquals(active, cancellation)) Finish("Остановлено"); }
        catch (Exception error) { if (ReferenceEquals(active, cancellation)) { Finish("Ошибка выполнения"); Ui.Notice(this, error.Message); } }
        finally { cancellation.Dispose(); }
    }
    private async void StartRecording()
    {
        if (Busy || editing > 0 || !ready) return;
        if (!saveEnabled) { Ui.Notice(this, "Сначала восстановите библиотеку или экспортируйте её."); return; }
        int capacity = JsonData.MaximumBytes - JsonSerializer.SerializeToUtf8Bytes(document, JsonData.Options).Length - 65536;
        int availableEvents = 100000 - document.Library.Scenarios.SelectMany(x => x.Steps).Sum(x =>
            (x.PortableEvents?.Count ?? 0) + (x.Events is JsonElement raw && raw.ValueKind == JsonValueKind.Array ? raw.GetArrayLength() : 0));
        if (capacity < 4096 || availableEvents < 1)
        { Ui.Notice(this, "В библиотеке мало места. Экспортируйте и удалите ненужные записи."); return; }
        var cancellation = new CancellationTokenSource(); active = cancellation; recording = true;
        SetBusyControls(); tray.Visible = true; Hide();
        try
        {
            await Countdown(document.Preferences.RecordingDelay, "Запись", cancellation.Token);
            var capture = new Recorder(document.Preferences, message => BeginInvoke(() =>
            {
                if (recording && ReferenceEquals(active, cancellation)) { Stop(); Ui.Notice(this, message); }
            }), capacity, availableEvents);
            recorder = capture; capture.Start(); recordingTimer.Start(); SetStatus("Идёт запись");
        }
        catch (OperationCanceledException) { if (ReferenceEquals(active, cancellation)) Finish("Запись отменена"); cancellation.Dispose(); }
        catch (Exception error) { if (ReferenceEquals(active, cancellation)) { Finish("Запись недоступна"); Ui.Notice(this, error.Message); } cancellation.Dispose(); }
    }
    private async Task Countdown(double seconds, string label, CancellationToken token)
    {
        var watch = System.Diagnostics.Stopwatch.StartNew();
        while (watch.Elapsed.TotalSeconds < seconds)
        {
            token.ThrowIfCancellationRequested(); SetStatus($"{label} через {Math.Ceiling(seconds - watch.Elapsed.TotalSeconds):0} с");
            await Task.Delay(TimeSpan.FromSeconds(Math.Max(0, Math.Min(0.1, seconds - watch.Elapsed.TotalSeconds))), token);
        }
        token.ThrowIfCancellationRequested();
    }
    private void Stop()
    {
        var cancellation = active;
        if (cancellation is null) return;
        cancellation.Cancel();
        if (!recording) return;
        var captured = recorder?.Stop(); recorder = null; var area = Current?.Area;
        Finish(captured is null ? "Запись пуста" : "Запись сохранена");
        if (captured is not null)
        {
            int number = 1; while (document.Library.Scenarios.Any(x => x.Name == $"Запись {number}")) number++;
            var scenario = new Scenario { Name = $"Запись {number}", Icon = "record", Steps = [captured], Area = area };
            if (!Commit(next => { next.Library.Scenarios.Add(scenario); next.Library.Selected = scenario.Id; }))
            {
                var recovery = new LibraryTransfer { Library = new Library { Scenarios = [scenario], Selected = scenario.Id }, Preferences = document.Preferences };
                try
                {
                    string path = Path.Combine(folder, $"Recording-recovery-{Guid.NewGuid():N}.click.json");
                    recovery.Validate();
                    JsonData.AtomicWrite(path, JsonSerializer.SerializeToUtf8Bytes(recovery, JsonData.Options), false);
                    Ui.Notice(this, $"Запись сохранена отдельно для восстановления: {path}");
                }
                catch (Exception error)
                {
                    document.Library.Scenarios.Add(scenario);
                    document.Library.Selected = scenario.Id;
                    RefreshWorkspace();
                    Ui.Notice(this, $"Запись доступна в окне приложения. Экспортируйте её перед выходом. {error.Message}");
                }
            }
        }
        cancellation.Dispose();
    }
    private void Finish(string result)
    {
        recorder?.Dispose(); recorder = null; active = null; recording = false;
        recordingTimer.Stop(); tray.Visible = false; SetStatus(result); Show(); Activate(); SetBusyControls();
        if (closeWhenDone) BeginInvoke(Close);
    }
    private void SetStatus(string text)
    {
        status.Text = text; tray.Text = ("Click · " + text)[..Math.Min(63, 8 + text.Length)];
    }
    private void SetBusyControls()
    {
        scenarios.Enabled = create.Enabled = settings.Enabled = more.Enabled = !Busy;
        details.Enabled = addStep.Enabled = chooseArea.Enabled = loopMode.Enabled = repetitions.Enabled = !Busy && Current is not null;
        cards.Enabled = !Busy;
        start.Text = Busy ? "■  Остановить" : "▶  Запустить";
        start.Enabled = Busy || ready && Current?.Runnable == true;
        record.Visible = !Busy; record.Enabled = ready;
    }
    private void ApplyTheme()
    {
        bool dark = document.Preferences.Appearance == "dark";
        if (document.Preferences.Appearance == "system")
        {
            try
            {
                using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize");
                dark = key?.GetValue("AppsUseLightTheme") is int value && value == 0;
            }
            catch { dark = false; }
        }
        BackColor = dark ? Color.FromArgb(30, 32, 31) : Color.FromArgb(249, 250, 249);
        ForeColor = dark ? Color.Gainsboro : Color.FromArgb(34, 41, 38);
        void Paint(Control control, Color surface)
        {
            if(control == sidebar) surface = dark ? Color.FromArgb(37,41,39) : Ui.Sidebar;
            if(control is Card card) { surface=dark?Color.FromArgb(38,42,40):Color.White; card.CardColor=surface; }
            if(control is Button button)
            {
                button.BackColor=button==start ? Ui.Accent : dark?Color.FromArgb(49,53,51):Color.White;
                button.ForeColor=button==start?Color.White:ForeColor;
            }
            else { control.BackColor=surface; if(control is Label label && label.ForeColor!=Color.DimGray && label.ForeColor!=Color.Gray && label.ForeColor!=Ui.Accent) label.ForeColor=ForeColor; }
            foreach(Control child in control.Controls) Paint(child,surface);
        }
        foreach(Control child in Controls) Paint(child,BackColor);
        scenarios.ForeColor = ForeColor;
        scenarios.Invalidate();
    }

    private void CaptureUi(string directory)
    {
        try
        {
            Directory.CreateDirectory(directory); ready = true; RefreshWorkspace();
            SaveScreenshot(this, Path.Combine(directory, "workspace.png"));
            foreach (var (name, dialog) in new (string, Form)[]
            {
                ("creator", new ScenarioDialog()), ("settings", new SettingsDialog(document.Preferences)),
                ("onboarding", new OnboardingDialog(document.Preferences)), ("about", new AboutDialog()),
                ("step", new StepDialog(new ActionStep { Kind = "nudge" }, document.Preferences))
            })
            {
                using (dialog) { dialog.Show(this); Application.DoEvents(); SaveScreenshot(dialog, Path.Combine(directory, name + ".png")); dialog.Close(); }
            }
        }
        catch (Exception error)
        {
            Environment.ExitCode = 1;
            File.WriteAllText(Path.Combine(directory, "ui-check-error.txt"), error.ToString());
        }
        finally { Close(); }
    }
    private static void SaveScreenshot(Form form, string path)
    {
        Application.DoEvents();
        using var bitmap = new Bitmap(form.Width, form.Height);
        form.DrawToBitmap(bitmap, new Rectangle(Point.Empty, bitmap.Size)); bitmap.Save(path);
    }
}

internal sealed class Card : Panel
{
    [System.ComponentModel.DesignerSerializationVisibility(System.ComponentModel.DesignerSerializationVisibility.Hidden)]
    public Color CardColor { get; set; } = Color.White;
    [System.ComponentModel.DesignerSerializationVisibility(System.ComponentModel.DesignerSerializationVisibility.Hidden)]
    public Color Tint { get; set; } = Ui.Accent;
    [System.ComponentModel.DesignerSerializationVisibility(System.ComponentModel.DesignerSerializationVisibility.Hidden)]
    public string StepTitle { get; set; } = "";
    [System.ComponentModel.DesignerSerializationVisibility(System.ComponentModel.DesignerSerializationVisibility.Hidden)]
    public string StepSummary { get; set; } = "";
    [System.ComponentModel.DesignerSerializationVisibility(System.ComponentModel.DesignerSerializationVisibility.Hidden)]
    public string Symbol { get; set; } = "mouse";
    [System.ComponentModel.DesignerSerializationVisibility(System.ComponentModel.DesignerSerializationVisibility.Hidden)]
    public int Number { get; set; }
    public Card() { DoubleBuffered=true; ResizeRedraw=true; }
    protected override void OnPaintBackground(PaintEventArgs e)
    {
        e.Graphics.Clear(Parent?.BackColor ?? CardColor); e.Graphics.SmoothingMode=SmoothingMode.AntiAlias;
        using var shape=Shapes.Rounded(new RectangleF(.5f,.5f,Width-1,Height-1),9);
        using var brush=new SolidBrush(CardColor); e.Graphics.FillPath(brush,shape);
        using var border=new Pen(Color.FromArgb(218,224,221)); e.Graphics.DrawPath(border,shape);
    }
    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e); var g=e.Graphics; g.SmoothingMode=SmoothingMode.AntiAlias;
        using var muted=new Pen(Color.FromArgb(155,164,159),1.2f);
        for(int y=29;y<=37;y+=4) g.DrawLine(muted,13,y,22,y);
        using var numberFont=new Font("Consolas",8.5f);
        TextRenderer.DrawText(g,Number.ToString("00"),numberFont,new Rectangle(31,23,25,24),Color.Gray,TextFormatFlags.VerticalCenter);
        var box=new RectangleF(62,18,32,32); using var chip=Shapes.Rounded(box,8);
        using var chipFill=new SolidBrush(Color.FromArgb(25,Tint)); g.FillPath(chipFill,chip);
        StudioSymbols.Draw(g,Symbol,new RectangleF(69,25,18,18),Tint);
        using var titleFont=new Font("Segoe UI Semibold",9.75f); using var detailFont=new Font("Segoe UI",9);
        TextRenderer.DrawText(g,StepTitle,titleFont,new Rectangle(105,13,Math.Max(1,Width-160),22),ForeColor,TextFormatFlags.EndEllipsis|TextFormatFlags.SingleLine|TextFormatFlags.VerticalCenter);
        TextRenderer.DrawText(g,StepSummary,detailFont,new Rectangle(105,36,Math.Max(1,Width-160),20),Color.Gray,TextFormatFlags.EndEllipsis|TextFormatFlags.SingleLine);
    }
}

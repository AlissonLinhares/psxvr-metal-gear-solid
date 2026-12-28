using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Threading.Tasks;
using System.Windows.Forms;
using System.Xml.Serialization;

namespace ReIntegral
{
    public sealed partial class Launcher : Form
    {
        private const string Title = "PSX VR: Metal Gear Solid";
        private readonly string dataDirectory, settingsPath;
        private readonly TextBox discOne = new TextBox(), discTwo = new TextBox();
        private readonly NeonCombo resolution = new NeonCombo(), startLevel = new NeonCombo();
        private readonly NeonSegments vrMovement = new NeonSegments(new[] { "head", "controller" }, new[] { "Head", "Controller" });
        private readonly NeonSegments vrTurn = new NeonSegments(new[] { "smooth", "snap" }, new[] { "Smooth", "Snap" });
        private readonly NeonCheck vrRoomScale = new NeonCheck(), vrBody = new NeonCheck(), allWeapons = new NeonCheck();
        private readonly NeonCheck recordVideo = new NeonCheck(), recordVoice = new NeonCheck();
        private readonly NeonCard nostalgicExperience = new NeonCard(), modernExperience = new NeonCard();
        private readonly NeonCheck modernHeadshot = new NeonCheck(), modernNoDamageCooldown = new NeonCheck(), modernEnemyRange = new NeonCheck();
        private readonly NeonCheck modernHearing = new NeonCheck(), modernCameraAlert = new NeonCheck(), modernCameraAnyFirearm = new NeonCheck();
        private readonly NeonSlider vrHeight = new NeonSlider { Minimum = -50, Maximum = 50, LargeChange = 5 };
        private readonly NeonLabel vrHeightValue = new NeonLabel();
        private readonly TextBox recordFolder = new TextBox();
        private readonly NeonButton play = new NeonButton { Filled = true }, save = new NeonButton();
        private readonly NeonLabel saveState = new NeonLabel();
        private readonly NeonLabel status = new NeonLabel();
        private readonly Timer timer = new Timer();
        private readonly object logLock = new object();
        private readonly NeonTabs tabs = new NeonTabs();
        private readonly Font bold = Neon.Font(14, FontStyle.Bold);
        private readonly FileStream instanceLock;
        private IRendererSession godot;
        private Settings activeSettings;
        private Process game;
        private StreamWriter log;
        private string logPath, activeArguments;
        private bool validating;
        // What settings.xml holds, as XML, to tell whether the window has unsaved changes.
        private string savedSettings;

        public Launcher(string directory)
        {
            dataDirectory = directory;
            Directory.CreateDirectory(dataDirectory);
            Directory.CreateDirectory(Path.Combine(dataDirectory, "logs"));
            instanceLock = new FileStream(Path.Combine(dataDirectory, "launcher.lock"), FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None);
            settingsPath = Path.Combine(dataDirectory, "settings.xml");
            Text = Title + " — " + BuildInfo.Version;
            Icon = Icon.ExtractAssociatedIcon(typeof(Launcher).Assembly.Location);
            SuspendLayout();
            BackColor = Neon.Background;
            ForeColor = Neon.Text;
            Font = Neon.Font(14);
            // The layout below is written in 96 DPI pixels and scaled once by
            // WindowFit.ScaleToSystemDpi after it is built.
            AutoScaleMode = AutoScaleMode.None;
            ClientSize = new Size(820, 648);
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BuildLayout();
            LoadSettings(Settings.Load(settingsPath));
            savedSettings = SettingsSnapshot();
            WatchChanges(tabs);
            ShowSaveState();
            timer.Interval = 400;
            timer.Tick += TickGame;
            timer.Start();
            FormClosing += ClosingLauncher;
            FormClosed += delegate { timer.Dispose(); instanceLock.Dispose(); };
            HandleCreated += delegate { Neon.DarkTitleBar(Handle); };
            WindowFit.ScaleToSystemDpi(this);
            ResumeLayout(false);
            Load += delegate { WindowFit.ToWorkingArea(this); };
            Shown += async delegate { await FindDiscs(Path.GetDirectoryName(typeof(Launcher).Assembly.Location), IsDisc); };
        }

        // The window: logo, tabs, one page and the footer. Pages are 752 wide, in two columns.
        private const int Side = 34, PageWidth = 752, ColumnWidth = 364, SecondColumn = 388;

        private void BuildLayout()
        {
            var hero = new NeonHero();
            hero.SetBounds(0, 0, 820, 154);
            Controls.Add(hero);
            tabs.SetBounds(Side, 158, PageWidth, 412);
            tabs.Font = Neon.Font(15, FontStyle.Bold | FontStyle.Italic);
            Controls.Add(tabs);
            BuildDisplay();
            BuildVr();
            BuildExtras();
            BuildFooter();
        }

        private void BuildFooter()
        {
            startupBar.SetBounds(0, 574, 820, 3);
            startupBar.Visible = false;
            Controls.Add(startupBar);
            status.SetBounds(Side, 587, 440, 24);
            status.Text = "Ready.";
            Controls.Add(status);
            saveState.SetBounds(Side, 611, 440, 22);
            saveState.ForeColor = Neon.Accent;
            Controls.Add(saveState);
            save.Text = "Save";
            save.Font = Neon.Font(16, FontStyle.Bold | FontStyle.Italic);
            save.SetBounds(484, 591, 126, 40);
            save.Click += delegate { SaveFromWindow(); };
            Controls.Add(save);
            play.Text = "Play";
            play.Font = Neon.Font(20, FontStyle.Bold | FontStyle.Italic);
            play.SetBounds(614, 587, 172, 48);
            play.Click += async delegate { await Play(); };
            Controls.Add(play);
            AcceptButton = play;
        }

        protected override bool ProcessCmdKey(ref Message message, Keys key)
        {
            if (tabs.Enabled && (key == (Keys.Control | Keys.Tab) || key == (Keys.Control | Keys.Shift | Keys.Tab)))
            {
                tabs.Cycle(key == (Keys.Control | Keys.Tab) ? 1 : -1);
                return true;
            }
            return base.ProcessCmdKey(ref message, key);
        }

        private Panel Page(string title)
        {
            var page = tabs.AddPage(title);
            page.Font = Font;
            return page;
        }

        private static NeonLabel LabelAt(Control parent, string text, int x, int y, int width)
        {
            var label = new NeonLabel { Text = text };
            label.SetBounds(x, y, width, 20);
            parent.Controls.Add(label);
            return label;
        }

        private static void HintAt(Control parent, string text, int y)
        {
            var hint = LabelAt(parent, text, 0, y, PageWidth);
            hint.Font = Neon.Font(12.5F);
            hint.ForeColor = Neon.Muted;
        }

        private static void CheckAt(Control parent, NeonCheck field, string text, string hint, int x, int y)
        {
            field.Text = text;
            field.Hint = hint;
            field.SetBounds(x, y, ColumnWidth, hint.Length == 0 ? 24 : 38);
            parent.Controls.Add(field);
        }

        private static void PathRow(Control page, TextBox field, int y, EventHandler browse)
        {
            var frame = new NeonField(field);
            frame.SetBounds(0, y, 632, 32);
            page.Controls.Add(frame);
            var button = new NeonButton { Text = "Browse…", Square = true };
            button.SetBounds(642, y, 110, 32);
            button.Click += browse;
            page.Controls.Add(button);
        }

        private void DiscRow(Panel page, TextBox field, int number, int y)
        {
            LabelAt(page, "Integral Japan — Disc " + number + (number == 1 ? " (SLPM-86247)" : " (SLPM-86248)"), 0, y, 500);
            PathRow(page, field, y + 24, delegate {
                using (var dialog = new OpenFileDialog { Filter = DiscFilter, CheckFileExists = true, Title = "Select Integral Disc " + number })
                    if (dialog.ShowDialog(this) == DialogResult.OK) field.Text = dialog.FileName;
            });
        }

        private const string DiscFilter = "PlayStation disc images (*.cue;*.chd;*.bin;*.img;*.iso;*.mdf)|*.cue;*.chd;*.bin;*.img;*.iso;*.mdf|All files (*.*)|*.*";

        private void BuildDisplay()
        {
            var page = Page("Discs and display");
            DiscRow(page, discOne, 1, 4);
            DiscRow(page, discTwo, 2, 80);
            HintAt(page, "CUE/BIN, CHD, or a raw BIN, IMG or ISO (2352 bytes per sector). Keep a CUE beside its BIN.", 148);
            HintAt(page, "Discs in the same folder as the launcher are found automatically.", 172);
            LabelAt(page, "Output resolution", 0, 212, 300);
            resolution.SetBounds(0, 236, 240, 32);
            resolution.Items.AddRange(DisplaySettings.Resolutions);
            page.Controls.Add(resolution);
        }

        private void BuildVr()
        {
            var page = Page("VR");
            LabelAt(page, "Left stick walks towards", 0, 0, ColumnWidth);
            vrMovement.SetBounds(0, 22, ColumnWidth, 30);
            page.Controls.Add(vrMovement);
            LabelAt(page, "Right stick turning", 0, 58, ColumnWidth);
            vrTurn.SetBounds(0, 80, ColumnWidth, 30);
            page.Controls.Add(vrTurn);
            LabelAt(page, "Height adjustment", SecondColumn, 0, 200);
            vrHeightValue.SetBounds(SecondColumn + 204, 0, ColumnWidth - 204, 20);
            vrHeightValue.TextAlign = ContentAlignment.MiddleRight;
            vrHeightValue.ForeColor = Neon.Accent;
            page.Controls.Add(vrHeightValue);
            vrHeight.SetBounds(SecondColumn, 22, ColumnWidth, 30);
            vrHeight.ValueChanged += delegate { ShowHeight(); };
            page.Controls.Add(vrHeight);
            ShowHeight();
            CheckAt(page, vrRoomScale, "Room-scale", "Snake follows you when you step physically", SecondColumn, 56);
            CheckAt(page, vrBody, "Snake's body", "See your arms, chest and legs; off shows only the gloves", SecondColumn, 97);
            HintAt(page, "Start your OpenXR runtime first (SteamVR, Meta Quest Link/Air Link, Virtual Desktop, WMR).", 137);
            BuildExperience(page);
        }

        // Nostalgic or Modern VR: two radio buttons drawn as cards, so only one can be chosen.
        // The Modern options stay as they are while Nostalgic is chosen, dimmed.
        private void BuildExperience(Panel page)
        {
            LabelAt(page, "Gameplay", 0, 158, 300).Font = bold;
            Card(page, nostalgicExperience, "Nostalgic (Recommended)", "Minimal changes to the gameplay", 0);
            Card(page, modernExperience, "Modern VR (Experimental)", "Choose the changes below", SecondColumn);
            CheckAt(page, modernHeadshot, "Headshots", "Enemies only", 0, 242);
            CheckAt(page, modernNoDamageCooldown, "No damage cooldown", "Enemies only", SecondColumn, 242);
            CheckAt(page, modernEnemyRange, "Longer enemy vision and attack range", "The radar stays the same", 0, 285);
            CheckAt(page, modernHearing, "Soldiers hear unsuppressed firearms anywhere", "", SecondColumn, 284);
            CheckAt(page, modernCameraAlert, "Destroyed cameras make guards investigate", "", 0, 328);
            CheckAt(page, modernCameraAnyFirearm, "Any firearm can destroy cameras", "", SecondColumn, 328);
            modernExperience.CheckedChanged += delegate { ShowExperience(); };
        }

        private void Card(Panel page, NeonCard card, string title, string hint, int x)
        {
            card.Text = title;
            card.Hint = hint;
            card.Font = bold;
            card.SetBounds(x, 181, ColumnWidth, 56);
            page.Controls.Add(card);
        }

        private void ShowExperience()
        {
            foreach (var option in ModernOptions) option.Enabled = modernExperience.Checked;
        }

        private NeonCheck[] ModernOptions
        {
            get { return new[] { modernHeadshot, modernNoDamageCooldown, modernEnemyRange, modernHearing, modernCameraAlert, modernCameraAnyFirearm }; }
        }

        private void ShowHeight()
        {
            vrHeightValue.Text = vrHeight.Value.ToString("+0;-0;0") + " cm";
        }

        private void BuildExtras()
        {
            var page = Page("Extras");
            CheckAt(page, allWeapons, "All weapons and items", "", 0, 4);
            LabelAt(page, "Start level", 0, 48, 300);
            startLevel.MaxDropDownItems = 14;
            startLevel.Items.AddRange(StageList.Entries);
            startLevel.SetBounds(0, 72, 632, 32);
            page.Controls.Add(startLevel);
            CheckAt(page, recordVideo, "Record gameplay", "", 0, 132);
            CheckAt(page, recordVoice, "Record my voice too", "", SecondColumn, 132);
            recordVideo.CheckedChanged += delegate { recordVoice.Enabled = recordVideo.Checked; };
            LabelAt(page, "Save recordings in", 0, 172, 300);
            PathRow(page, recordFolder, 196, delegate {
                using (var dialog = new FolderBrowserDialog { Description = "Choose where gameplay recordings are saved",
                    SelectedPath = Directory.Exists(recordFolder.Text) ? recordFolder.Text : Path.GetDirectoryName(GameLaunch.DefaultRecordFolder()) })
                    if (dialog.ShowDialog(this) == DialogResult.OK) recordFolder.Text = dialog.SelectedPath;
            });
        }

        private void LoadSettings(Settings value)
        {
            discOne.Text = value.DiscOne; discTwo.Text = value.DiscTwo;
            // A size typed in an older launcher stays available.
            if (!resolution.Items.Contains(value.Resolution ?? "")) resolution.Items.Add(value.Resolution ?? "");
            resolution.SelectedItem = value.Resolution ?? "";
            vrRoomScale.Checked = value.VrRoomScale;
            vrBody.Checked = value.VrBody;
            vrHeight.Value = Math.Max(vrHeight.Minimum, Math.Min(vrHeight.Maximum, value.VrHeightCm));
            vrMovement.SelectedItem = value.VrMovement == "controller" ? "controller" : "head";
            vrTurn.SelectedItem = value.VrTurn == "snap" ? "snap" : "smooth";
            modernExperience.Checked = value.IsModernExperience;
            nostalgicExperience.Checked = !value.IsModernExperience;
            modernHeadshot.Checked = value.ModernHeadshot;
            modernNoDamageCooldown.Checked = value.ModernNoDamageCooldown;
            modernEnemyRange.Checked = value.ModernEnemyRange;
            modernHearing.Checked = value.ModernHearing;
            modernCameraAlert.Checked = value.ModernCameraAlert;
            modernCameraAnyFirearm.Checked = value.ModernCameraAnyFirearm;
            ShowExperience();
            allWeapons.Checked = value.AllWeapons;
            startLevel.SelectedItem = StageList.Find(value.Stage);
            recordVideo.Checked = value.VrRecordVideo;
            recordVoice.Checked = value.VrRecordVoice;
            recordVoice.Enabled = recordVideo.Checked;
            recordFolder.Text = String.IsNullOrWhiteSpace(value.VrRecordFolder) ? GameLaunch.DefaultRecordFolder() : value.VrRecordFolder;
            LoadRenderers();
        }

        // Discs beside psxvr_mgs.exe are chosen by themselves, unless the saved ones are still there.
        // Like any other change, Save or Play keeps them.
        private async Task FindDiscs(string folder, Func<string, int, Task<bool>> isDisc)
        {
            var fields = new[] { discOne, discTwo };
            var before = new[] { discOne.Text, discTwo.Text };
            var wanted = new[] { !File.Exists(discOne.Text), !File.Exists(discTwo.Text) };
            if (!wanted[0] && !wanted[1]) return;
            string[] found;
            try { found = await DiscFinder.Find(folder, wanted, isDisc); }
            catch (IOException) { return; }
            catch (UnauthorizedAccessException) { return; }
            if (IsDisposed || validating || game != null) return;
            bool changed = false;
            for (int disc = 0; disc < 2; ++disc)
                if (found[disc] != null && fields[disc].Text == before[disc])
                {
                    fields[disc].Text = found[disc];
                    changed = true;
                }
            if (!changed) return;
            status.Text = found[0] != null && found[1] != null ? "Found both discs beside the launcher." :
                "Found Disc " + (found[0] != null ? 1 : 2) + " beside the launcher.";
        }

        private async Task<bool> IsDisc(string path, int number)
        {
            if (!SelectedRenderer.Available) return false;
            try
            {
                await GameLaunch.ValidateDisc(SelectedRenderer.Executable, path, number, dataDirectory);
                return true;
            }
            catch (IOException) { return false; }
            catch (InvalidDataException) { return false; }
            catch (System.ComponentModel.Win32Exception) { return false; }
        }

        private Settings ReadSettings()
        {
            string folder = AbsolutePath(recordFolder.Text);
            if (String.Equals(folder, GameLaunch.DefaultRecordFolder(), StringComparison.OrdinalIgnoreCase)) folder = "";
            var settings = new Settings { DiscOne = AbsolutePath(discOne.Text), DiscTwo = AbsolutePath(discTwo.Text),
                Resolution = resolution.Text.Trim(), VrRoomScale = vrRoomScale.Checked, VrBody = vrBody.Checked,
                VrHeightCm = vrHeight.Value,
                VrMovement = vrMovement.SelectedItem, VrTurn = vrTurn.SelectedItem,
                AllWeapons = allWeapons.Checked, Stage = ((StageEntry)startLevel.SelectedItem).Id,
                VrRecordVideo = recordVideo.Checked, VrRecordVoice = recordVoice.Checked, VrRecordFolder = folder,
                VrExperience = modernExperience.Checked ? Settings.ModernExperience : Settings.NostalgicExperience,
                ModernHeadshot = modernHeadshot.Checked, ModernNoDamageCooldown = modernNoDamageCooldown.Checked,
                ModernEnemyRange = modernEnemyRange.Checked, ModernHearing = modernHearing.Checked,
                ModernCameraAlert = modernCameraAlert.Checked, ModernCameraAnyFirearm = modernCameraAnyFirearm.Checked };
            ApplyFixedValues(settings, SelectedRenderer);
            return settings;
        }

        private void SaveFromWindow()
        {
            try
            {
                var settings = ReadSettings();
                DisplaySettings.Validate(settings);
                SaveSettings(settings);
                saveState.Text = "Settings saved.";
            }
            catch (Exception error) { ShowError("The settings were not saved.\n" + error.Message); }
        }

        private void SaveSettings(Settings settings)
        {
            settings.Save(settingsPath);
            savedSettings = Snapshot(settings);
            ShowSaveState();
        }

        // Save is only available while the window differs from settings.xml and no game is starting or running.
        private void ShowSaveState()
        {
            bool changed = SettingsSnapshot() != savedSettings;
            save.Enabled = changed && tabs.Enabled;
            saveState.Text = changed ? "Unsaved changes" : "";
        }

        private void WatchChanges(Control parent)
        {
            EventHandler changed = delegate { ShowSaveState(); };
            foreach (Control control in parent.Controls)
            {
                if (control is TextBox || control is ComboBox) control.TextChanged += changed;
                if (control is ComboBox) ((ComboBox)control).SelectedIndexChanged += changed;
                if (control is CheckBox) ((CheckBox)control).CheckedChanged += changed;
                if (control is RadioButton) ((RadioButton)control).CheckedChanged += changed;
                if (control is NeonSlider) ((NeonSlider)control).ValueChanged += changed;
                if (control is NeonSegments) ((NeonSegments)control).SelectedIndexChanged += changed;
                WatchChanges(control);
            }
        }

        // Null while a path in the window is not valid, such as one still being typed.
        private string SettingsSnapshot()
        {
            try { return Snapshot(ReadSettings()); }
            catch (ArgumentException) { return null; }
            catch (NotSupportedException) { return null; }
            catch (IOException) { return null; }
        }

        private static string Snapshot(Settings settings)
        {
            using (var writer = new StringWriter())
            {
                new XmlSerializer(typeof(Settings)).Serialize(writer, settings);
                return writer.ToString();
            }
        }

        private static string AbsolutePath(string value)
        {
            return String.IsNullOrWhiteSpace(value) ? "" : Path.GetFullPath(value.Trim());
        }

        private void ShowError(string message, MessageBoxIcon icon = MessageBoxIcon.Error)
        {
            MessageBox.Show(this, message, Title, MessageBoxButtons.OK, icon);
        }
    }

    internal static class WindowFit
    {
        // Scale a layout written in 96 DPI pixels to the system DPI. This is done by hand because
        // AutoScaleMode.Dpi on .NET Framework scales the size of some controls twice (9x instead of
        // 3x at 300%). Neon.Font already returns scaled fonts, so only bounds are scaled here.
        public static void ScaleToSystemDpi(Form form)
        {
            if (Math.Abs(Neon.Scale - 1F) > 0.01F) form.Scale(new SizeF(Neon.Scale, Neon.Scale));
        }

        // After DPI scaling a fixed-size dialog can be taller than the screen
        // (for example a 4K monitor at 300%, which is 1280x720 logical). Keep it
        // on screen and let the user scroll instead of cutting off the buttons.
        public static void ToWorkingArea(Form form)
        {
            Rectangle area = Screen.FromControl(form).WorkingArea;
            if (form.Width <= area.Width && form.Height <= area.Height) return;
            form.AutoScroll = true;
            Neon.DarkScrollBars(form.Handle);
            // Leave room for the vertical scrollbar so it does not force a horizontal one too.
            int width = form.Height > area.Height ? form.Width + SystemInformation.VerticalScrollBarWidth : form.Width;
            form.Size = new Size(Math.Min(width, area.Width), Math.Min(form.Height, area.Height));
            form.Location = new Point(area.Left + (area.Width - form.Width) / 2, area.Top + (area.Height - form.Height) / 2);
            // Start at the top (banner) instead of scrolling to the focused tab control.
            form.Shown += delegate { form.AutoScrollPosition = Point.Empty; };
        }
    }

    public static class Program
    {
        [STAThread]
        public static int Main(string[] args)
        {
            AppContext.SetSwitch("Switch.System.IO.UseLegacyPathHandling", false);
            AppContext.SetSwitch("Switch.System.IO.BlockLongPaths", false);
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            try
            {
                if (args.Length == 3 && args[0] == "--self-check") return SelfCheck.Run(args[1], args[2]);
                if (args.Length != 0) throw new ArgumentException("Start psxvr_mgs.exe without arguments.");
                using (var runtime = PortableRuntime.OpenWithWindow(Path.Combine(local, "psxvr_mgs")))
                {
                    if (runtime == null) return 0; // Closed while the files were being unpacked.
                    GameLaunch.RuntimeDirectory = runtime.Directory;
                    // Settings, saves and logs stay in the folder used since the first launcher.
                    using (var launcher = new Launcher(Path.Combine(local, "RE-INTEGRAL"))) Application.Run(launcher);
                }
                return 0;
            }
            catch (PortableRuntimeException error)
            {
                MessageBox.Show(error.Message, "PSX VR: Metal Gear Solid", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
            catch (Exception error)
            {
                MessageBox.Show(error.Message + "\n\nClose any other launcher instance. If settings.xml is damaged, move it aside and try again.",
                    "PSX VR: Metal Gear Solid", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
        }
    }
}

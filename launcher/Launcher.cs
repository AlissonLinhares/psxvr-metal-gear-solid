using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Windows.Forms;

namespace ReIntegral
{
    public sealed partial class Launcher : Form
    {
        private const string Title = "PSX VR: Metal Gear Solid";
        private readonly string dataDirectory, settingsPath;
        private readonly TextBox discOne = new TextBox(), discTwo = new TextBox();
        private readonly ComboBox resolution = new ComboBox(), startLevel = new ComboBox();
        private readonly ComboBox vrMovement = new ComboBox(), vrTurn = new ComboBox();
        private readonly CheckBox vrRoomScale = new CheckBox(), allWeapons = new CheckBox();
        private readonly CheckBox recordVideo = new CheckBox(), recordVoice = new CheckBox();
        private readonly RadioButton nostalgicExperience = new RadioButton(), modernExperience = new RadioButton();
        private readonly CheckBox modernHeadshot = new CheckBox(), modernNoDamageCooldown = new CheckBox(), modernEnemyRange = new CheckBox();
        private readonly CheckBox modernHearing = new CheckBox(), modernCameraAlert = new CheckBox(), modernCameraAnyFirearm = new CheckBox();
        private readonly TrackBar vrHeight = new TrackBar { Minimum = -50, Maximum = 50, TickFrequency = 10, SmallChange = 1, LargeChange = 5 };
        private readonly Label vrHeightValue = new Label();
        private readonly TextBox recordFolder = new TextBox();
        private readonly Button play = new Button();
        private readonly Label status = new Label();
        private readonly Timer timer = new Timer();
        private readonly object logLock = new object();
        private readonly TabControl tabs = new TabControl();
        private readonly FileStream instanceLock;
        private IRendererSession godot;
        private Settings activeSettings;
        private Process game;
        private StreamWriter log;
        private string logPath, activeArguments;
        private bool validating;

        public Launcher(string directory)
        {
            dataDirectory = directory;
            Directory.CreateDirectory(dataDirectory);
            Directory.CreateDirectory(Path.Combine(dataDirectory, "logs"));
            instanceLock = new FileStream(Path.Combine(dataDirectory, "launcher.lock"), FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None);
            settingsPath = Path.Combine(dataDirectory, "settings.xml");
            Text = Title + " — " + BuildInfo.Version;
            SuspendLayout();
            Font = new Font("Segoe UI", 9F);
            // The layout below is written in 96 DPI pixels and scaled once by
            // WindowFit.ScaleToSystemDpi after it is built.
            AutoScaleMode = AutoScaleMode.None;
            ClientSize = new Size(720, 748);
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BuildLayout();
            LoadSettings(Settings.Load(settingsPath));
            timer.Interval = 400;
            timer.Tick += TickGame;
            timer.Start();
            FormClosing += ClosingLauncher;
            FormClosed += delegate { timer.Dispose(); instanceLock.Dispose(); };
            WindowFit.ScaleToSystemDpi(this);
            ResumeLayout(false);
            Load += delegate { WindowFit.ToWorkingArea(this); };
        }

        private void BuildLayout()
        {
            BuildBanner();
            tabs.SetBounds(16, 188, 688, 500);
            Controls.Add(tabs);
            BuildDisplay();
            BuildVr();
            BuildExtras();
            play.Text = "Play";
            play.SetBounds(550, 700, 154, 34);
            play.Click += async delegate { await Play(); };
            Controls.Add(play);
            AcceptButton = play;
        }

        private TabPage Page(string title)
        {
            var page = new TabPage(title) { Padding = new Padding(12), UseVisualStyleBackColor = true, AutoScroll = true };
            tabs.TabPages.Add(page);
            return page;
        }

        private static void LabelAt(Control parent, string text, int y, int width = 500)
        {
            parent.Controls.Add(new Label { Text = text, Left = 16, Top = y, Width = width, Height = 24 });
        }

        private static Button AddButton(Control parent, string text, int x, int y, EventHandler action)
        {
            var button = new Button { Text = text, Left = x, Top = y, Width = 130, Height = 34 };
            button.Click += action;
            parent.Controls.Add(button);
            return button;
        }

        private static void CheckAt(Control parent, CheckBox field, string text, int y)
        {
            field.Text = text;
            field.SetBounds(16, y, 630, 26);
            parent.Controls.Add(field);
        }

        private static void ChoiceAt(Control parent, ComboBox field, int y, int width, params object[] choices)
        {
            field.DropDownStyle = ComboBoxStyle.DropDownList;
            field.Items.AddRange(choices);
            field.SetBounds(16, y, width, 28);
            parent.Controls.Add(field);
        }

        private void DiscRow(TabPage page, TextBox field, int number, int y)
        {
            LabelAt(page, "Integral Japan — Disc " + number + (number == 1 ? " (SLPM-86247)" : " (SLPM-86248)"), y);
            field.SetBounds(16, y + 27, 505, 26);
            page.Controls.Add(field);
            AddButton(page, "Browse…", 532, y + 23, delegate {
                using (var dialog = new OpenFileDialog { Filter = DiscFilter, CheckFileExists = true, Title = "Select Integral Disc " + number })
                    if (dialog.ShowDialog(this) == DialogResult.OK) field.Text = dialog.FileName;
            });
        }

        private const string DiscFilter = "PlayStation disc images (*.cue;*.chd;*.bin;*.img;*.iso;*.mdf)|*.cue;*.chd;*.bin;*.img;*.iso;*.mdf|All files (*.*)|*.*";

        private void BuildDisplay()
        {
            var page = Page("Discs and display");
            DiscRow(page, discOne, 1, 16);
            DiscRow(page, discTwo, 2, 85);
            LabelAt(page, "CUE/BIN, CHD, or a raw BIN, IMG or ISO (2352 bytes per sector). Keep a CUE beside its BIN.", 151);
            LabelAt(page, "Output resolution", 185);
            resolution.SetBounds(16, 212, 220, 28);
            resolution.Items.AddRange(DisplaySettings.Resolutions);
            page.Controls.Add(resolution);
        }

        private void BuildVr()
        {
            var page = Page("VR");
            LabelAt(page, "Start your OpenXR runtime first (SteamVR, Meta Quest Link/Air Link, Virtual Desktop, WMR).", 16, 640);
            LabelAt(page, "Left stick walks towards", 56, 260);
            ChoiceAt(page, vrMovement, 83, 220, "head", "controller");
            LabelAt(page, "Right stick turning", 128, 260);
            ChoiceAt(page, vrTurn, 155, 220, "smooth", "snap");
            vrHeightValue.SetBounds(300, 56, 340, 24);
            page.Controls.Add(vrHeightValue);
            vrHeight.SetBounds(292, 80, 340, 45);
            vrHeight.ValueChanged += delegate { ShowHeight(); };
            page.Controls.Add(vrHeight);
            vrHeight.BackColor = SystemColors.Window;
            ShowHeight();
            vrRoomScale.Text = "Room-scale: Snake follows you when you step physically";
            vrRoomScale.SetBounds(300, 135, 340, 40);
            page.Controls.Add(vrRoomScale);
            BuildExperience(page);
        }

        // Nostalgic or Modern VR Experience: two radio buttons, so only one can be chosen.
        // The Modern options stay as they are while Nostalgic is chosen, greyed out.
        private void BuildExperience(TabPage page)
        {
            var group = new GroupBox { Text = "Gameplay" };
            group.SetBounds(16, 196, 640, 262);
            page.Controls.Add(group);
            nostalgicExperience.Text = "Nostalgic Experience";
            nostalgicExperience.SetBounds(12, 20, 616, 22);
            group.Controls.Add(nostalgicExperience);
            group.Controls.Add(new Label { Text = "Minimal changes to the gameplay.", Left = 30, Top = 42, Width = 598, Height = 20 });
            modernExperience.Text = "Modern VR Experience";
            modernExperience.SetBounds(12, 68, 616, 22);
            group.Controls.Add(modernExperience);
            ModernOption(group, modernHeadshot, "Headshots (enemies only)", 92, 22);
            ModernOption(group, modernNoDamageCooldown, "No damage cooldown (enemies only)", 114, 22);
            ModernOption(group, modernEnemyRange, "Longer vision and attack range for soldiers and cameras, and Metal Gear's range " +
                "for all enemies. The radar stays the same.", 136, 36);
            ModernOption(group, modernHearing, "Soldiers are more sensitive to noise: living enemies hear unsuppressed firearms " +
                "anywhere in the level.", 172, 36);
            ModernOption(group, modernCameraAlert, "Destroyed cameras make guards investigate", 208, 22);
            ModernOption(group, modernCameraAnyFirearm, "Cameras can be destroyed with any firearm", 230, 22);
            modernExperience.CheckedChanged += delegate { ShowExperience(); };
        }

        private static void ModernOption(GroupBox group, CheckBox field, string text, int y, int height)
        {
            field.Text = text;
            field.CheckAlign = ContentAlignment.TopLeft;
            field.TextAlign = ContentAlignment.TopLeft;
            field.SetBounds(30, y, 598, height);
            group.Controls.Add(field);
        }

        private void ShowExperience()
        {
            foreach (var option in ModernOptions) option.Enabled = modernExperience.Checked;
        }

        private CheckBox[] ModernOptions
        {
            get { return new[] { modernHeadshot, modernNoDamageCooldown, modernEnemyRange, modernHearing, modernCameraAlert, modernCameraAnyFirearm }; }
        }

        private void ShowHeight()
        {
            vrHeightValue.Text = "Height adjustment: " + vrHeight.Value.ToString("+0;-0;0") + " cm";
        }

        private void BuildExtras()
        {
            var page = Page("Extras");
            CheckAt(page, allWeapons, "All Weapons and Items", 14);
            LabelAt(page, "Start Level", 50);
            startLevel.MaxDropDownItems = 20;
            ChoiceAt(page, startLevel, 75, 505, StageList.Entries);
            CheckAt(page, recordVideo, "Record gameplay", 118);
            CheckAt(page, recordVoice, "Record my voice too", 148);
            recordVideo.CheckedChanged += delegate { recordVoice.Enabled = recordVideo.Checked; };
            LabelAt(page, "Save recordings in", 184);
            recordFolder.SetBounds(16, 211, 505, 26);
            page.Controls.Add(recordFolder);
            AddButton(page, "Browse…", 532, 207, delegate {
                using (var dialog = new FolderBrowserDialog { Description = "Choose where gameplay recordings are saved",
                    SelectedPath = Directory.Exists(recordFolder.Text) ? recordFolder.Text : Path.GetDirectoryName(GameLaunch.DefaultRecordFolder()) })
                    if (dialog.ShowDialog(this) == DialogResult.OK) recordFolder.Text = dialog.SelectedPath;
            });
        }

        private void LoadSettings(Settings value)
        {
            discOne.Text = value.DiscOne; discTwo.Text = value.DiscTwo;
            resolution.Text = value.Resolution;
            vrRoomScale.Checked = value.VrRoomScale;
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

        private Settings ReadSettings()
        {
            string folder = AbsolutePath(recordFolder.Text);
            if (String.Equals(folder, GameLaunch.DefaultRecordFolder(), StringComparison.OrdinalIgnoreCase)) folder = "";
            var settings = new Settings { DiscOne = AbsolutePath(discOne.Text), DiscTwo = AbsolutePath(discTwo.Text),
                Resolution = resolution.Text.Trim(), VrRoomScale = vrRoomScale.Checked, VrHeightCm = vrHeight.Value,
                VrMovement = (string)vrMovement.SelectedItem, VrTurn = (string)vrTurn.SelectedItem,
                AllWeapons = allWeapons.Checked, Stage = ((StageEntry)startLevel.SelectedItem).Id,
                VrRecordVideo = recordVideo.Checked, VrRecordVoice = recordVoice.Checked, VrRecordFolder = folder,
                VrExperience = modernExperience.Checked ? Settings.ModernExperience : Settings.NostalgicExperience,
                ModernHeadshot = modernHeadshot.Checked, ModernNoDamageCooldown = modernNoDamageCooldown.Checked,
                ModernEnemyRange = modernEnemyRange.Checked, ModernHearing = modernHearing.Checked,
                ModernCameraAlert = modernCameraAlert.Checked, ModernCameraAnyFirearm = modernCameraAnyFirearm.Checked };
            ApplyFixedValues(settings, SelectedRenderer);
            return settings;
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
        // Scale a layout written in 96 DPI pixels to the system DPI. This is done
        // by hand because AutoScaleMode.Dpi on .NET Framework scales the size of
        // Label and TabControl twice (9x instead of 3x at 300%). Fonts are in
        // points and already follow the DPI, so only bounds are scaled here.
        public static void ScaleToSystemDpi(Form form)
        {
            float factor;
            using (Graphics screen = Graphics.FromHwnd(IntPtr.Zero)) factor = screen.DpiX / 96F;
            if (Math.Abs(factor - 1F) > 0.01F) form.Scale(new SizeF(factor, factor));
        }

        // After DPI scaling a fixed-size dialog can be taller than the screen
        // (for example a 4K monitor at 300%, which is 1280x720 logical). Keep it
        // on screen and let the user scroll instead of cutting off the buttons.
        public static void ToWorkingArea(Form form)
        {
            Rectangle area = Screen.FromControl(form).WorkingArea;
            if (form.Width <= area.Width && form.Height <= area.Height) return;
            form.AutoScroll = true;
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
            try
            {
                if (args.Length != 0) throw new ArgumentException("Start RE-INTEGRAL.exe without arguments.");
                string data = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "RE-INTEGRAL");
                using (var launcher = new Launcher(data)) Application.Run(launcher);
                return 0;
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

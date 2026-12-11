using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Windows.Forms;

namespace ReIntegral
{
    public sealed partial class Launcher : Form
    {
        private readonly string dataDirectory, settingsPath;
        private readonly TextBox discOne = new TextBox(), discTwo = new TextBox();
        private readonly TextBox textPack = new TextBox(), voicePack = new TextBox();
        private readonly ComboBox resolution = new ComboBox(), mantis = new ComboBox();
        private readonly CheckBox wide = new CheckBox(), fullscreen = new CheckBox();
        private readonly CheckBox textureCorrection = new CheckBox();
        private readonly CheckBox geometryPrecision = new CheckBox(), depthBuffer = new CheckBox();
        private readonly CheckBox bonus = new CheckBox(), invulnerable = new CheckBox();
        private readonly CheckBox autoCard = new CheckBox(), overlay = new CheckBox();
        private readonly CheckBox allWeapons = new CheckBox();
        private readonly CheckBox fastLoading = new CheckBox(), codecTurbo = new CheckBox();
        private readonly CheckBox vrMode = new CheckBox(), vrRoomScale = new CheckBox(), vrLens = new CheckBox();
        private readonly CheckBox vrRecordTas = new CheckBox(), tasOnMonitor = new CheckBox();
        private readonly CheckBox vrRecordVideo = new CheckBox(), vrRecordVoice = new CheckBox();
        private readonly ComboBox vrMovement = new ComboBox(), vrTurn = new ComboBox();
        private readonly NumericUpDown vrHeight = new NumericUpDown { Minimum = -50, Maximum = 50, Increment = 1 };
        private readonly TextBox stage = new TextBox(), frames = new TextBox(), advanced = new TextBox();
        private readonly Button play = new Button();
        private readonly Label status = new Label();
        private readonly Timer timer = new Timer();
        private readonly object logLock = new object();
        private readonly TabControl tabs = new TabControl();
        private readonly FileStream instanceLock;
        private ModsPanel mods;
        private IRendererSession godot;
        private Settings activeSettings;
        private Process game;
        private StreamWriter log;
        private string activeArguments;
        private DateTime started;
        private int rapidRestarts;
        private bool smoke;
        private bool validating;

        public Launcher(string directory, bool smokeTest, string replayTas = null, bool replayHeadset = false)
        {
            pendingReplay = replayTas;
            pendingReplayHeadset = replayHeadset;
            dataDirectory = directory;
            smoke = smokeTest;
            Directory.CreateDirectory(dataDirectory);
            Directory.CreateDirectory(Path.Combine(dataDirectory, "logs"));
            instanceLock = new FileStream(Path.Combine(dataDirectory, "launcher.lock"), FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None);
            settingsPath = Path.Combine(dataDirectory, "settings.xml");
            Text = "RE:INTEGRAL — " + BuildInfo.Version;
            SuspendLayout();
            Font = new Font("Segoe UI", 9F);
            // The layout below is written in 96 DPI pixels and scaled once by
            // WindowFit.ScaleToSystemDpi after it is built.
            AutoScaleMode = AutoScaleMode.None;
            ClientSize = new Size(720, 632);
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BuildLayout();
            LoadSettings(Settings.Load(settingsPath));
            mods.Changed += delegate { Guard(SaveMods); };
            mods.BusyChanged += delegate { play.Enabled = !mods.Busy && game == null && !validating; };
            timer.Interval = 400;
            timer.Tick += TickGame;
            timer.Start();
            FormClosing += ClosingLauncher;
            FormClosed += delegate { timer.Dispose(); instanceLock.Dispose(); };
            WindowFit.ScaleToSystemDpi(this);
            ResumeLayout(false);
            Load += delegate { WindowFit.ToWorkingArea(this); };
            if (pendingReplay != null) Shown += async delegate { await ReplayTas(pendingReplay, !pendingReplayHeadset); };
        }

        private void BuildLayout()
        {
            BuildBanner();
            tabs.SetBounds(16, 188, 688, 365);
            Controls.Add(tabs);
            BuildDisplay();
            BuildGraphics();
            BuildGameplay();
            BuildVr();
            BuildLanguages();
            mods = new ModsPanel(dataDirectory, true);
            Page("Mods").Controls.Add(mods);
            BuildAdvanced();
            play.Text = "Save and play";
            play.SetBounds(550, 564, 154, 34);
            play.Click += async delegate { await Play(); };
            Controls.Add(play);
            AddButton(Controls, "Save settings", 16, 564, delegate { Guard(Save); });
            AddButton(Controls, "Open logs", 154, 564, delegate { Guard(delegate { OpenFolder("logs"); }); });
            AddButton(Controls, "Open save folder", 292, 564, delegate { Guard(delegate { OpenFolder(""); }); });
            var notice = new Label { Text = "Unofficial project; not affiliated with or endorsed by Konami", Left = 16, Top = 607, Width = 688, Height = 20 };
            Controls.Add(notice);
        }

        private TabPage Page(string title)
        {
            var page = new TabPage(title) { Padding = new Padding(12), UseVisualStyleBackColor = true, AutoScroll = true };
            tabs.TabPages.Add(page);
            return page;
        }

        private static void LabelAt(Control parent, string text, int y)
        {
            parent.Controls.Add(new Label { Text = text, Left = 16, Top = y, Width = 640, Height = 24 });
        }

        private static void AddButton(Control.ControlCollection controls, string text, int x, int y, EventHandler action)
        {
            var button = new Button { Text = text, Left = x, Top = y, Width = 130, Height = 34 };
            button.Click += action;
            controls.Add(button);
        }

        private void DiscRow(TabPage page, TextBox field, int number, int y)
        {
            LabelAt(page, "Integral Japan — Disc " + number + (number == 1 ? " (SLPM-86247)" : " (SLPM-86248)"), y);
            field.SetBounds(16, y + 27, 505, 26);
            page.Controls.Add(field);
            AddButton(page.Controls, "Browse…", 532, y + 23, delegate {
                using (var dialog = new OpenFileDialog { Filter = "PlayStation disc cues (*.cue)|*.cue", CheckFileExists = true, Title = "Select Integral Disc " + number })
                    if (dialog.ShowDialog(this) == DialogResult.OK) field.Text = dialog.FileName;
            });
        }

        private void BuildDisplay()
        {
            var page = Page("Discs and display");
            DiscRow(page, discOne, 1, 16);
            DiscRow(page, discTwo, 2, 85);
            LabelAt(page, "Keep each CUE beside its matching BIN. No extraction or VR disc is needed.", 151);
            LabelAt(page, "Output resolution", 173);
            resolution.SetBounds(16, 200, 220, 28);
            resolution.Items.AddRange(DisplaySettings.Resolutions);
            page.Controls.Add(resolution);
            CheckAt(page, wide, "Widescreen (expand the scene view)", 237);
            CheckAt(page, fullscreen, "Fullscreen", 267);
            LabelAt(page, "Widescreen uses the selected resolution's aspect. Turn it off for original 4:3.", 297);
        }

        private static void CheckAt(Control parent, CheckBox field, string text, int y)
        {
            field.Text = text;
            field.SetBounds(16, y, 630, 26);
            parent.Controls.Add(field);
        }

        private void BuildGameplay()
        {
            var page = Page("Gameplay");
            CheckAt(page, bonus, "Start with Stealth Camouflage and Bandana", 18);
            CheckAt(page, invulnerable, "Invulnerability (testing; scripted deaths still apply)", 58);
            CheckAt(page, autoCard, "Use owned access cards without equipping them", 98);
            CheckAt(page, fastLoading, "Faster map loading (experimental)", 138);
            LabelAt(page, "Psycho Mantis memory reading: off, random, or a numeric seed", 185);
            mantis.SetBounds(16, 214, 280, 28);
            mantis.Items.AddRange(new object[] { "off", "random" });
            page.Controls.Add(mantis);
            LabelAt(page, "Controller-port swap: F2 or press both sticks (L3 + R3).", 260);
            CheckAt(page, codecTurbo, "Hold Triangle to fast-forward Codec dialogue", 295);
            LabelAt(page, "Bonus items persist in ordinary saves. Other options apply to this launch.", 335);
        }

        private void BuildVr()
        {
            var page = Page("VR");
            CheckAt(page, vrMode, "VR mode (OpenXR headset, Godot renderer; first person with 6DoF head tracking)", 18);
            LabelAt(page, "Start your OpenXR runtime first (SteamVR, Meta Quest Link/Air Link, Virtual Desktop, WMR).", 50);
            LabelAt(page, "Left stick walks towards", 92);
            vrMovement.DropDownStyle = ComboBoxStyle.DropDownList;
            vrMovement.Items.AddRange(new object[] { "head", "controller" });
            vrMovement.SetBounds(16, 119, 220, 28);
            page.Controls.Add(vrMovement);
            LabelAt(page, "Right stick turning", 160);
            vrTurn.DropDownStyle = ComboBoxStyle.DropDownList;
            vrTurn.Items.AddRange(new object[] { "smooth", "snap" });
            vrTurn.SetBounds(16, 187, 220, 28);
            page.Controls.Add(vrTurn);
            page.Controls.Add(new Label { Text = "Height adjustment (cm): raise it if your feet sink into the floor", Left = 280, Top = 92, Width = 380, Height = 24 });
            vrHeight.SetBounds(280, 119, 100, 28);
            page.Controls.Add(vrHeight);
            LabelAt(page, "Right stick click recentres. Menus, Codec and cutscenes appear on a virtual screen.", 232);
            LabelAt(page, "Fist punches. A wall, B drops the magazine, X crouch, Y Codec, left menu button Start.", 262);
            LabelAt(page, "Grip holds, trigger uses/fires. Backpack behind you, radar on the chest, holsters on the hips.", 292);
            CheckAt(page, vrRoomScale, "Room-scale: Snake follows you when you step physically", 318);
            CheckAt(page, vrLens, "Physical lenses: binoculars and PSG1 show the view in their own lens (no cinema screen)", 344);
            CheckAt(page, vrRecordTas, "Record TAS: save this session's controls and VR movements to a .tas file", 384);
            CheckAt(page, tasOnMonitor, "Replay TAS on the monitor (no headset needed)", 412);
            AddButton(page.Controls, "Replay TAS…", 16, 444, delegate {
                using (var dialog = new OpenFileDialog { Filter = "TAS recordings (*.tas)|*.tas", CheckFileExists = true,
                    Title = "Replay a TAS recording", InitialDirectory = TasSession.Folder(dataDirectory) })
                    if (dialog.ShowDialog(this) == DialogResult.OK) { var unused = ReplayTas(dialog.FileName, tasOnMonitor.Checked); }
            });
            AddButton(page.Controls, "TAS folder", 158, 444, delegate {
                Directory.CreateDirectory(TasSession.Folder(dataDirectory));
                Guard(delegate { OpenFolder("tas"); });
            });
            LabelAt(page, "Recordings start at boot. A replay plays itself, then gives you the controls back.", 484);
            CheckAt(page, vrRecordVideo, "Record gameplay (video + game audio, 5-minute MP4 files in Videos/RE-INTEGRAL)", 520);
            CheckAt(page, vrRecordVoice, "Record my voice too (microphone, separate WAV file beside each MP4)", 548);
        }

        private void BuildAdvanced()
        {
            var page = Page("Developer options");
            CheckAt(page, overlay, "Show debug overlay", 12);
            overlay.Width = 290;
            CheckAt(page, allWeapons, "All weapons and items, full ammunition (refilled each stage)", 12);
            allWeapons.SetBounds(320, 12, 340, 26);
            LabelAt(page, "Startup stage (normally title)                 Frame limit (0 = unlimited)", 52);
            stage.SetBounds(16, 80, 260, 26);
            frames.SetBounds(320, 80, 260, 26);
            page.Controls.Add(stage);
            page.Controls.Add(frames);
            LabelAt(page, "Additional engine arguments (applied after the options above)", 124);
            advanced.SetBounds(16, 155, 646, 82);
            advanced.Multiline = true;
            advanced.ScrollBars = ScrollBars.Vertical;
            page.Controls.Add(advanced);
            AddButton(page.Controls, "Show command", 16, 252, delegate { Guard(ShowCommand); });
            AddButton(page.Controls, "Argument help", 160, 252, delegate { Guard(ShowHelp); });
            LabelAt(page, "Quote paths containing spaces. Direct stage entry does not set campaign state.", 297);
        }

        private void LanguageRow(TabPage page, TextBox field, string label, int y)
        {
            LabelAt(page, label, y);
            field.SetBounds(16, y + 27, 505, 26);
            page.Controls.Add(field);
            AddButton(page.Controls, "Browse…", 532, y + 23, delegate {
                using (var dialog = new OpenFileDialog { Filter = "Language packs (*.mgslang)|*.mgslang", CheckFileExists = true })
                    if (dialog.ShowDialog(this) == DialogResult.OK) field.Text = dialog.FileName;
            });
        }

        private void BuildLanguages()
        {
            var page = Page("Languages");
            LanguageRow(page, textPack, "Text pack — inventory and matched dialogue", 16);
            LanguageRow(page, voicePack, "Speech pack — voices with their timed subtitles", 94);
            LabelAt(page, "Leave a field empty to use Integral. Packs are imported from your own discs.", 180);
            LabelAt(page, "Coverage is partial: unmatched dialogue and movies retain Integral English.", 216);
            LabelAt(page, "Integral stages, models and game scripts remain in use.", 252);
            AddButton(page.Controls, "Use Integral", 16, 282, delegate { textPack.Clear(); voicePack.Clear(); });
            AddButton(page.Controls, "Import from discs…", 164, 282, delegate { Guard(ImportLanguage); });
        }

        private void ImportLanguage()
        {
            using (var dialog = new LanguageImportDialog(dataDirectory, discOne.Text, discTwo.Text))
            {
                if (dialog.ShowDialog(this) != DialogResult.OK) return;
                textPack.Text = dialog.PackPath;
                voicePack.Text = dialog.PackPath;
                Save();
                status.Text = "Language imported and selected for text and speech.";
            }
        }

        private void LoadSettings(Settings value)
        {
            discOne.Text = value.DiscOne; discTwo.Text = value.DiscTwo;
            textPack.Text = value.TextPack; voicePack.Text = value.VoicePack;
            resolution.Text = value.Resolution; wide.Checked = value.Widescreen;
            fullscreen.Checked = value.Fullscreen; bonus.Checked = value.BonusItems;
            textureCorrection.Checked = value.TextureCorrection;
            geometryPrecision.Checked = value.GeometryPrecision;
            depthBuffer.Checked = value.DepthBuffer;
            invulnerable.Checked = value.Invulnerable; autoCard.Checked = value.AutoCard;
            fastLoading.Checked = value.FastLoading; codecTurbo.Checked = value.CodecTurbo;
            vrMode.Checked = value.VrMode; vrRoomScale.Checked = value.VrRoomScale; vrLens.Checked = value.VrPhysicalLenses;
            vrRecordTas.Checked = value.VrRecordTas; tasOnMonitor.Checked = value.TasReplayOnMonitor;
            vrRecordVideo.Checked = value.VrRecordVideo;
            vrRecordVoice.Checked = value.VrRecordVoice;
            vrHeight.Value = Math.Max(vrHeight.Minimum, Math.Min(vrHeight.Maximum, value.VrHeightCm));
            vrMovement.SelectedItem = value.VrMovement == "controller" ? "controller" : "head";
            vrTurn.SelectedItem = value.VrTurn == "snap" ? "snap" : "smooth";
            overlay.Checked = value.DebugOverlay; allWeapons.Checked = value.AllWeapons; mantis.Text = value.MantisMemory;
            stage.Text = value.Stage; frames.Text = value.Frames; advanced.Text = value.Advanced;
            mods.LoadMods(value.Mods);
            godotMode.SelectedIndex = value.GodotLegacyRendering ? 1 : 0;
            sharpText.Checked = value.GodotSharpText;
            nativeDithering.Checked = value.GodotDithering;
            ditherScale.Value = value.GodotDitherScale;
            smoothColor.SelectedIndex = Math.Max(0, Array.IndexOf(SmoothColorModes, value.GodotSmoothColor));
            LoadRenderers(value.RendererId);
        }

        private Settings ReadSettings()
        {
            return new Settings { DiscOne = AbsolutePath(discOne.Text), DiscTwo = AbsolutePath(discTwo.Text),
                TextPack = AbsolutePath(textPack.Text), VoicePack = AbsolutePath(voicePack.Text),
                Resolution = resolution.Text.Trim(), Widescreen = wide.Checked, Fullscreen = fullscreen.Checked,
                TextureCorrection = textureCorrection.Checked,
                GeometryPrecision = geometryPrecision.Checked, DepthBuffer = depthBuffer.Checked,
                BonusItems = bonus.Checked, Invulnerable = invulnerable.Checked, AutoCard = autoCard.Checked,
                FastLoading = fastLoading.Checked, CodecTurbo = codecTurbo.Checked,
                VrMode = vrMode.Checked, VrRoomScale = vrRoomScale.Checked, VrPhysicalLenses = vrLens.Checked,
                VrRecordTas = vrRecordTas.Checked, TasReplayOnMonitor = tasOnMonitor.Checked,
                VrRecordVideo = vrRecordVideo.Checked, VrRecordVoice = vrRecordVoice.Checked, VrHeightCm = (int)vrHeight.Value, VrMovement = (string)vrMovement.SelectedItem ?? "head",
                VrTurn = (string)vrTurn.SelectedItem ?? "smooth",
                DebugOverlay = overlay.Checked, AllWeapons = allWeapons.Checked, MantisMemory = mantis.Text.Trim(), Stage = stage.Text.Trim(),
                Frames = frames.Text.Trim(), Advanced = advanced.Text.Replace("\r", " ").Replace("\n", " "),
                RendererId = SelectedRenderer.Id, GodotLegacyRendering = godotMode.SelectedIndex == 1,
                GodotSharpText = sharpText.Checked, GodotDithering = nativeDithering.Checked,
                GodotDitherScale = ditherScale.Value, GodotSmoothColor = SmoothColorModes[Math.Max(0, smoothColor.SelectedIndex)], Mods = mods.ReadMods() };
        }

        private static string AbsolutePath(string value)
        {
            return String.IsNullOrWhiteSpace(value) ? "" : Path.GetFullPath(value.Trim());
        }

        private void Save()
        {
            var settings = ReadSettings();
            SelectedRenderer.Arguments(settings);
            settings.Save(settingsPath);
            status.Text = "Settings saved in " + dataDirectory;
        }

        private void SaveMods()
        {
            var settings = Settings.Load(settingsPath);
            settings.Mods = mods.ReadMods();
            settings.Save(settingsPath);
        }

        private void ShowCommand()
        {
            SelectedRenderer.RequireAvailable();
            MessageBox.Show(this, GameLaunch.Quote(SelectedRenderer.Executable) + " " + SelectedRenderer.Arguments(ReadSettings()), "Launch command");
        }

        private void ShowHelp()
        {
            SelectedRenderer.RequireAvailable();
            using (var process = Process.Start(GameLaunch.StartInfo(SelectedRenderer.Executable, "--help", dataDirectory)))
            {
                string help = process.StandardOutput.ReadToEnd();
                string error = process.StandardError.ReadToEnd();
                process.WaitForExit();
                if (process.ExitCode != 0) throw new IOException(error);
                MessageBox.Show(this, help, "Engine arguments");
            }
        }

        private void OpenFolder(string name)
        {
            Process.Start(new ProcessStartInfo(Path.Combine(dataDirectory, name)) { UseShellExecute = true });
        }

        private void Guard(Action action)
        {
            try { action(); }
            catch (Exception error) { MessageBox.Show(this, error.Message, "RE:INTEGRAL", MessageBoxButtons.OK, MessageBoxIcon.Error); }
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
                string data = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "RE-INTEGRAL");
                bool smoke = args.Length == 3 && args[0] == "--smoke-ui" && args[1] == "--data-dir";
                string replay = null;
                bool headset = false;
                if (smoke) data = Path.GetFullPath(args[2]);
                else if (args.Length >= 2 && args[0] == "--replay-tas")
                {
                    // RE-INTEGRAL.exe --replay-tas <file.tas> [--headset] [--data-dir <folder>]
                    replay = Path.GetFullPath(args[1]);
                    for (int index = 2; index < args.Length; ++index)
                    {
                        if (args[index] == "--headset") headset = true;
                        else if (args[index] == "--data-dir" && index + 1 < args.Length) data = Path.GetFullPath(args[++index]);
                        else throw new ArgumentException("Usage: RE-INTEGRAL.exe --replay-tas <file.tas> [--headset] [--data-dir <folder>]");
                    }
                }
                else if (args.Length != 0) throw new ArgumentException("Launch RE-INTEGRAL.exe without arguments to configure the game.");
                using (var launcher = new Launcher(data, smoke, replay, headset)) Application.Run(launcher);
                return 0;
            }
            catch (Exception error)
            {
                MessageBox.Show(error.Message + "\n\nClose any other launcher instance. If settings.xml is damaged, move it aside and try again.",
                    "RE:INTEGRAL startup", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
        }
    }
}

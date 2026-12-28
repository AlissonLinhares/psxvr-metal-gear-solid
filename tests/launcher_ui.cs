using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using ReIntegral;

/*
 * Checks the launcher window itself, off screen and without starting the game.
 * launcher_ui <config/stages.json> [folder for a picture of each tab]
 * The window is laid out and checked at 100%, 150%, 200% and 300% of the screen size.
 */
internal static class LauncherUiTest
{
    private const BindingFlags Private = BindingFlags.Instance | BindingFlags.NonPublic;

    private static void Require(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }

    private static T Field<T>(object target, string name)
    {
        return (T)target.GetType().GetField(name, Private).GetValue(target);
    }

    private static void SetField(object target, string name, object value)
    {
        target.GetType().GetField(name, Private).SetValue(target, value);
    }

    private static Settings Read(Launcher launcher)
    {
        return (Settings)typeof(Launcher).GetMethod("ReadSettings", Private).Invoke(launcher, null);
    }

    private static IEnumerable<Control> All(Control root)
    {
        return root.Controls.Cast<Control>().SelectMany(child => new[] { child }.Concat(All(child)));
    }

    private static Launcher Open(string directory)
    {
        var launcher = new Launcher(directory) { StartPosition = FormStartPosition.Manual, Location = new Point(-20000, -20000), ShowInTaskbar = false };
        // A window larger than the screen is moved onto it (WindowFit): take it away again before it is shown.
        launcher.Load += delegate { launcher.Location = new Point(-20000, -20000); };
        launcher.Show();
        return launcher;
    }

    private static void Pump(Func<bool> done, int seconds, string message)
    {
        var deadline = Stopwatch.StartNew();
        while (!done())
        {
            Require(deadline.Elapsed.TotalSeconds < seconds, message);
            Application.DoEvents();
            System.Threading.Thread.Sleep(20);
        }
    }

    private static void CheckStages(string config)
    {
        var data = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(File.ReadAllText(config));
        var linked = ((System.Collections.IEnumerable)data["stages"]).Cast<string>().OrderBy(id => id, StringComparer.Ordinal);
        var listed = StageList.Entries.Select(entry => entry.Id).OrderBy(id => id, StringComparer.Ordinal);
        Require(linked.SequenceEqual(listed), "Start Level must list every stage of the game exactly once: " +
            String.Join(", ", linked.Except(listed).Concat(listed.Except(linked))));
        Require(StageList.Entries.Select(entry => entry.Name).Distinct().Count() == StageList.Entries.Length, "Two stages share a name");
        Require(StageList.Entries[0].Id == "title", "The normal start must come first");
        Require(StageList.Entries.All(entry => entry.Name.Contains(" ") && !Regex.IsMatch(entry.Name, "\\b[sd][0-9]{2}")
            || Regex.IsMatch(entry.Name, "^[A-Z][a-z]+$")), "A stage shows its id instead of a name");
    }

    private static void CheckWindow(string directory, string pictures)
    {
        // A profile of an older launcher, with every removed option on.
        File.WriteAllText(Path.Combine(directory, "settings.xml"), "<Settings><Version>1</Version><RendererId>legacy</RendererId>" +
            "<DiscOne>C:\\discs\\one.cue</DiscOne><TextPack>C:\\de.mgslang</TextPack><VoicePack>C:\\de.mgslang</VoicePack>" +
            "<Resolution>1920x1080</Resolution><Widescreen>true</Widescreen><Fullscreen>true</Fullscreen><BonusItems>true</BonusItems>" +
            "<Invulnerable>true</Invulnerable><AutoCard>true</AutoCard><FastLoading>true</FastLoading><CodecTurbo>true</CodecTurbo>" +
            "<VrMode>false</VrMode><VrTurn>snap</VrTurn><VrHeightCm>12</VrHeightCm><VrWorldSize>120</VrWorldSize>" +
            "<VrPhysicalLenses>false</VrPhysicalLenses><VrRecordTas>true</VrRecordTas><VrRecordVideo>true</VrRecordVideo>" +
            "<TasReplayOnMonitor>true</TasReplayOnMonitor><DebugOverlay>true</DebugOverlay><AllWeapons>true</AllWeapons>" +
            "<MantisMemory>random</MantisMemory><Stage>s13a</Stage><Frames>600</Frames><Advanced>--fast-loading 1</Advanced>" +
            "<SomethingUnknown>1</SomethingUnknown><Mods><VisualMod><Id>m</Id><Package>p</Package></VisualMod></Mods></Settings>");
        using (var launcher = Open(directory))
        {
            var tabs = Field<NeonTabs>(launcher, "tabs");
            Require(tabs.Pages.Select(page => page.Text).SequenceEqual(new[] { "Discs and display", "VR", "Extras" }),
                "Unexpected tabs");
            var buttons = All(launcher).OfType<Button>().Select(button => button.Text).ToList();
            Require(buttons.Distinct().OrderBy(text => text).SequenceEqual(new[] { "Browse…", "Play", "Save" }), "Unexpected buttons: " + String.Join(", ", buttons));
            Require(All(launcher).OfType<CheckBox>().Select(box => box.Text).OrderBy(text => text, StringComparer.Ordinal).SequenceEqual(new[] {
                "All weapons and items", "Any firearm can destroy cameras", "Destroyed cameras make guards investigate",
                "Headshots", "Longer enemy vision and attack range", "No damage cooldown", "Record gameplay", "Record my voice too",
                "Room-scale", "Snake's body", "Soldiers hear unsuppressed firearms anywhere" }
                .OrderBy(text => text, StringComparer.Ordinal)), "Unexpected checkboxes");
            Require(Hint(launcher, "modernHeadshot") == "Enemies only" && Hint(launcher, "modernNoDamageCooldown") == "Enemies only" &&
                Hint(launcher, "modernEnemyRange") == "The radar stays the same" &&
                Hint(launcher, "vrRoomScale") == "Snake follows you when you step physically" &&
                Hint(launcher, "vrBody") == "See your arms, chest and legs; off shows only the gloves", "An option lost its explanation");
            Require(All(launcher).OfType<RadioButton>().Select(box => box.Text).SequenceEqual(new[] {
                "Nostalgic (Recommended)", "Modern VR (Experimental)" }), "Unexpected experience choices");
            Require(Field<NeonCard>(launcher, "nostalgicExperience").Hint == "Minimal changes to the gameplay" &&
                Field<NeonCard>(launcher, "modernExperience").Hint == "Choose the changes below", "Unexpected experience explanations");
            CheckIdentity(launcher);
            var height = All(launcher).OfType<NeonSlider>().Single();
            Require(height.Minimum == -50 && height.Maximum == 50 && height.Value == 12, "Height slider range or saved value is wrong");
            Require(All(launcher).OfType<Label>().Any(label => label.Text == "+12 cm"), "The height value is not shown");
            height.Value = -3;
            Require(All(launcher).OfType<Label>().Any(label => label.Text == "-3 cm"), "The shown height does not follow the slider");

            var settings = Read(launcher);
            Require(settings.VrMode && settings.VrPhysicalLenses && !settings.Widescreen && !settings.Fullscreen, "Fixed VR values are wrong");
            Require(settings.DiscOne == "C:\\discs\\one.cue" && settings.Resolution == "1920x1080" && settings.VrTurn == "snap" &&
                settings.Stage == "s13a" && settings.AllWeapons && settings.VrRecordVideo && settings.VrHeightCm == -3, "Kept settings were lost");
            var body = Field<CheckBox>(launcher, "vrBody");
            Require(body.Checked && settings.VrBody && tabs.Pages[1].Controls.Contains(body), "Snake's body must be on, on the VR tab");
            body.Checked = false;
            Require(!Read(launcher).VrBody && Read(launcher).VrRoomScale == settings.VrRoomScale, "Snake's body cannot be turned off alone");
            body.Checked = true;
            Require(Read(launcher).VrBody, "Snake's body cannot be turned on again");
            Require(settings.Mods.Count == 0, "Mods are still passed to the game");
            Require(GameLaunch.Arguments(settings, true) == "--disc \"C:\\discs\\one.cue\" --disc-two \"\" --resolution 1920x1080 --stage s13a " +
                "--start-disc 2 --all-weapons 1 --vr 1", "Unexpected game options: " + GameLaunch.Arguments(settings, true));

            var level = Field<ComboBox>(launcher, "startLevel");
            Require(level.Items.Count == StageList.Entries.Length && level.Text == "Blast Furnace", "Start Level does not show the saved stage");
            level.SelectedIndex = 0;
            Require(Read(launcher).Stage == "title", "The first Start Level entry is not the normal start");
            var folder = Field<TextBox>(launcher, "recordFolder");
            Require(folder.Text == GameLaunch.DefaultRecordFolder() && Read(launcher).VrRecordFolder == "", "Default recordings folder is wrong");
            folder.Text = directory;
            Require(GameLaunch.RecordFolder(Read(launcher)) == directory, "The chosen recordings folder is ignored");
            folder.Text = GameLaunch.DefaultRecordFolder();
            Require(Field<CheckBox>(launcher, "recordVoice").Enabled, "Voice cannot be recorded with the video");

            CheckKeyboard(launcher);
            CheckExperience(launcher, settings, directory);
            CheckLayout(tabs, pictures, launcher);
            launcher.Close();
        }
        using (var launcher = Open(directory)) // The choice saved by CheckExperience comes back.
        {
            Require(Field<RadioButton>(launcher, "modernExperience").Checked && !Field<RadioButton>(launcher, "nostalgicExperience").Checked,
                "The saved Modern VR Experience was not restored");
            Require(!Field<CheckBox>(launcher, "modernHearing").Checked && Field<CheckBox>(launcher, "modernHeadshot").Checked &&
                Field<CheckBox>(launcher, "modernHearing").Enabled, "The saved Modern options were not restored");
            launcher.Close();
        }
    }

    private static readonly string[] ModernFields = { "modernHeadshot", "modernNoDamageCooldown", "modernEnemyRange",
        "modernHearing", "modernCameraAlert", "modernCameraAnyFirearm" };

    /* Only one experience can be chosen; the Modern options apply, and can be changed, only in Modern. */
    private static void CheckExperience(Launcher launcher, Settings old, string directory)
    {
        var nostalgic = Field<RadioButton>(launcher, "nostalgicExperience");
        var modern = Field<RadioButton>(launcher, "modernExperience");
        var options = ModernFields.Select(name => Field<CheckBox>(launcher, name)).ToArray();
        Require(!old.IsModernExperience && nostalgic.Checked && !modern.Checked, "A profile without a choice must start in Nostalgic");
        Require(options.All(option => option.Checked && !option.Enabled), "Modern options must default on, greyed out in Nostalgic");
        Require(GameLaunch.ExperienceEnvironment(old).Values.Count(value => value == "1") == 0, "Nostalgic passed a Modern switch");

        modern.Checked = true;
        Require(!nostalgic.Checked, "Both experiences are chosen at once");
        Require(options.All(option => option.Enabled), "Modern options stay greyed out in Modern");
        var settings = Read(launcher);
        Require(settings.VrExperience == "modern" && settings.ModernHeadshot && settings.ModernNoDamageCooldown && settings.ModernEnemyRange &&
            settings.ModernHearing && settings.ModernCameraAlert && settings.ModernCameraAnyFirearm, "Modern was not read from the window");
        for (int i = 0; i < options.Length; ++i)
        {
            options[i].Checked = false;
            var environment = GameLaunch.ExperienceEnvironment(Read(launcher));
            Require(environment.Values.Count(value => value == "1") == options.Length - 1 - i, "Unticking " + ModernFields[i] + " did nothing");
        }
        foreach (var option in options) option.Checked = true;

        nostalgic.Checked = true;
        Require(!modern.Checked && options.All(option => !option.Enabled && option.Checked), "Nostalgic must keep the Modern options, greyed out");
        settings = Read(launcher);
        Require(settings.VrExperience == "nostalgic" && settings.ModernHearing, "Nostalgic was not read from the window");
        Require(GameLaunch.ExperienceEnvironment(settings).Values.Count(value => value == "1") == 0, "Nostalgic passed a Modern switch");

        modern.Checked = true;
        Field<CheckBox>(launcher, "modernHearing").Checked = false;
        settings = Read(launcher);
        settings.Save(Path.Combine(directory, "settings.xml"));
    }

    private static string Hint(Launcher launcher, string field) { return Field<NeonCheck>(launcher, field).Hint; }

    /* The launcher has its own name and version: nothing of the project it started from is shown. */
    private static void CheckIdentity(Launcher launcher)
    {
        var file = FileVersionInfo.GetVersionInfo(typeof(Launcher).Assembly.Location);
        Require(Regex.IsMatch(BuildInfo.Version, "^[0-9]+[.][0-9]+[.][0-9]+$"), "The launcher version is not its own: " + BuildInfo.Version);
        Require(file.ProductVersion == BuildInfo.Version && file.FileVersion == BuildInfo.Version + ".0", "File version: " + file.FileVersion);
        Require(launcher.Text == "PSX VR: Metal Gear Solid — " + BuildInfo.Version, "Window title: " + launcher.Text);
        Require(Path.GetFileName(typeof(Launcher).Assembly.Location) == "psxvr_mgs.exe" && file.ProductName == "psxvr_mgs", "File name");
        string shown = String.Join("\n", All(launcher).Select(control => control.Text)) + file.FileDescription + file.ProductName + file.Comments +
            file.OriginalFilename + file.InternalName + file.CompanyName + launcher.Text;
        Require(shown.IndexOf("INTEGRAL", StringComparison.Ordinal) < 0, "The old name is still shown");
    }

    private static void Press(Control control, Keys key)
    {
        typeof(Control).GetMethod("OnKeyDown", Private).Invoke(control, new object[] { new KeyEventArgs(key) });
    }

    /* The controls drawn by the launcher itself must work with the keys Windows users expect. */
    private static void CheckKeyboard(Launcher launcher)
    {
        var tabs = Field<NeonTabs>(launcher, "tabs");
        var strip = tabs.Controls[0];
        Require(launcher.AcceptButton == Field<Button>(launcher, "play"), "Enter does not press Play");
        Require(tabs.SelectedIndex == 0 && strip.TabStop, "The tabs cannot be reached with the keyboard");
        Press(strip, Keys.Left);
        Require(tabs.SelectedIndex == 0, "Left moved before the first tab");
        Press(strip, Keys.Right);
        Require(tabs.SelectedIndex == 1 && tabs.Pages[1].Visible && !tabs.Pages[0].Visible, "Right does not open the next tab");
        var turn = Field<NeonSegments>(launcher, "vrTurn");
        Require(turn.TabStop && turn.SelectedItem == "snap", "Turning cannot be reached with the keyboard");
        Press(turn, Keys.Left);
        Require(Read(launcher).VrTurn == "smooth", "Left does not choose Smooth");
        Press(turn, Keys.Right);
        Require(Read(launcher).VrTurn == "snap", "Right does not choose Snap");
        var move = Field<NeonSegments>(launcher, "vrMovement");
        string before = move.SelectedItem;
        Press(move, Keys.Space);
        Require(Read(launcher).VrMovement != before, "Space does not change the walking direction");
        move.SelectedItem = before;
        var height = Field<NeonSlider>(launcher, "vrHeight");
        Press(height, Keys.Right);
        Press(height, Keys.PageUp);
        Require(height.Value == 3, "The keys do not move the height slider");
        Press(height, Keys.Home);
        Press(height, Keys.Left);
        Require(height.Value == -50, "The height slider runs past its start");
        height.Value = -3;
        tabs.SelectedIndex = 0;
    }

    /* A size typed in an older launcher, where the list could be edited, is kept. */
    private static void CheckOldResolution(string directory)
    {
        string path = Path.Combine(directory, "settings.xml");
        var settings = Settings.Load(path);
        string before = settings.Resolution;
        settings.Resolution = "2048x1536";
        settings.Save(path);
        using (var launcher = Open(directory))
        {
            Require(Read(launcher).Resolution == "2048x1536" && !Field<Button>(launcher, "save").Enabled, "A size of an older launcher was lost");
            launcher.Close();
        }
        settings.Resolution = before;
        settings.Save(path);
    }

    private static int TextWidth(Control control)
    {
        return TextRenderer.MeasureText(control.Text, control.Font, Size.Empty, TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix).Width;
    }

    /* Nothing may overlap, run past its parent or cut off its text. */
    private static void CheckInside(Control parent, IEnumerable<Control> children)
    {
        var controls = children.ToList();
        foreach (var control in controls)
        {
            string name = control.GetType().Name + " \"" + control.Text + "\"";
            Require(parent.ClientRectangle.Contains(control.Bounds), name + " runs past " + parent.Text);
            foreach (var other in controls)
                Require(other == control || !other.Bounds.IntersectsWith(control.Bounds), name + " overlaps " + other.Text);
            var check = control as NeonCheck;
            if (check != null) Require(check.RequiredWidth <= check.Width, name + " is cut off");
            if (control is NeonLabel || control is NeonButton || control is NeonCard)
                Require(TextWidth(control) <= control.Width && control.Font.Height <= control.Height + 1, name + " is cut off");
        }
    }

    private static void CheckLayout(NeonTabs tabs, string pictures, Form window)
    {
        Require(window.ClientSize.Width >= Neon.Px(820) - 1 || window.AutoScroll, "The window is not scaled");
        if (!window.AutoScroll) CheckInside(window, window.Controls.Cast<Control>());
        for (int index = 0; index < tabs.Pages.Count; ++index)
        {
            tabs.SelectedIndex = index;
            Application.DoEvents();
            var page = tabs.Pages[index];
            CheckInside(page, page.Controls.Cast<Control>());
            Picture(window, pictures, "launcher-" + (index + 1) + "-" + page.Text.ToLowerInvariant().Replace(' ', '-'));
        }
        if (pictures == null) return;
        var launcher = (Launcher)window;
        tabs.SelectedIndex = 1;
        Field<NeonCard>(launcher, "nostalgicExperience").Checked = true;
        Picture(window, pictures, "launcher-4-nostalgic");
        typeof(Launcher).GetMethod("SetBusy", Private).Invoke(launcher, new object[] { true });
        typeof(Launcher).GetMethod("ShowStartupProgress", Private).Invoke(launcher, new object[] { "Preparing your discs, only this once (42%)" });
        Picture(window, pictures, "launcher-5-starting");
        typeof(Launcher).GetMethod("FinishStartupProgress", Private).Invoke(launcher, null);
        typeof(Launcher).GetMethod("SetBusy", Private).Invoke(launcher, new object[] { false });
        Field<NeonCard>(launcher, "modernExperience").Checked = true;
    }

    [DllImport("user32.dll")]
    private static extern bool PrintWindow(IntPtr window, IntPtr target, int flags);

    /* The title bar as Windows shows it, and the rest as the controls draw it: off screen, Windows keeps no picture of that. */
    private static void Picture(Form window, string pictures, string name)
    {
        if (pictures == null) return;
        for (int i = 0; i < 10; ++i) { window.Refresh(); Application.DoEvents(); System.Threading.Thread.Sleep(15); }
        using (var picture = new Bitmap(window.Width, window.Height))
        {
            using (var graphics = Graphics.FromImage(picture))
            {
                IntPtr target = graphics.GetHdc();
                try { Require(PrintWindow(window.Handle, target, 2), "Cannot take a picture of the window"); }
                finally { graphics.ReleaseHdc(target); }
                using (var drawn = new Bitmap(window.Width, window.Height))
                {
                    window.DrawToBitmap(drawn, new Rectangle(Point.Empty, window.Size));
                    var client = window.RectangleToScreen(window.ClientRectangle);
                    client.Offset(-window.Left, -window.Top);
                    graphics.DrawImage(drawn, client, client, GraphicsUnit.Pixel);
                }
            }
            picture.Save(Path.Combine(pictures, name + "-" + (int)(Neon.Scale * 100) + ".png"));
        }
    }

    /* The window of the first start: progress, an error, and closing it halfway. */
    private static void CheckUnpackWindow(string pictures)
    {
        Exception failure = new IOException("disk full");
        foreach (bool closed in new[] { false, true })
        {
            bool stopped = false;
            var window = new UnpackWindow((progress, cancelled) => {
                progress.Report("Unpacking the game files (60%)");
                for (int i = 0; i < 100 && !cancelled(); ++i) System.Threading.Thread.Sleep(closed ? 50 : 6);
                stopped = cancelled();
                if (stopped) throw new OperationCanceledException();
                throw failure;
            }) { StartPosition = FormStartPosition.Manual, Location = new Point(-20000, -20000), ShowInTaskbar = false };
            using (window)
            {
                window.Show();
                Pump(() => All(window).Any(control => control.Text == "Unpacking the game files (60%)"), 5, "The first start does not show its progress");
                CheckInside(window, window.Controls.Cast<Control>());
                if (!closed) Picture(window, pictures, "launcher-6-first-start");
                if (closed) window.Close();
                Pump(() => window.IsDisposed, 10, "The window of the first start stays open");
                Require(closed ? stopped && window.Error is OperationCanceledException : window.Error == failure, "The first start lost its result");
            }
        }
    }

    /* Save writes the window to settings.xml without starting the game, and is only available with something to save. */
    private static void CheckSave(string directory)
    {
        string path = Path.Combine(directory, "settings.xml");
        int saved = Settings.Load(path).VrHeightCm, changed = saved == 7 ? 8 : 7;
        using (var launcher = Open(directory))
        {
            var save = Field<Button>(launcher, "save");
            var state = Field<Label>(launcher, "saveState");
            var height = Field<NeonSlider>(launcher, "vrHeight");
            Require(!save.Enabled && state.Text == "", "Save is available without a change");
            height.Value = changed;
            Require(save.Enabled && state.Text == "Unsaved changes", "A change does not make Save available");
            Require(Settings.Load(path).VrHeightCm == saved, "A change was saved without pressing Save");
            height.Value = saved;
            Require(!save.Enabled && state.Text == "", "Undoing a change leaves Save available");
            height.Value = changed;
            save.PerformClick();
            Require(Settings.Load(path).VrHeightCm == changed, "Save did not write the settings");
            Require(!save.Enabled && state.Text == "Settings saved.", "Save does not confirm");
            height.Value = saved;
            launcher.Close();
        }
        Require(Settings.Load(path).VrHeightCm == changed, "Closing the launcher saved a change");
    }

    /* Discs beside the launcher are recognised by content and chosen; working choices are never replaced. */
    private static void CheckFindDiscs(string directory)
    {
        string folder = Path.Combine(directory, "beside"), path = Path.Combine(directory, "settings.xml");
        Directory.CreateDirectory(folder);
        Func<string, string> at = name => Path.Combine(folder, name);
        // Misleading names on purpose; the content says which disc it is.
        foreach (string name in new[] { "a disc 1.cue", "b.cue", "notes.txt", "small.bin" }) File.WriteAllText(at(name), "");
        foreach (string name in new[] { "a disc 1.bin", "b.CHD" })
            using (var file = File.Create(at(name))) file.SetLength(60 * 1024 * 1024);
        var content = new Dictionary<string, int> { { "a disc 1.cue", 2 }, { "a disc 1.bin", 2 }, { "b.CHD", 1 } };
        Func<string, int, Task<bool>> isDisc = (file, number) => {
            int disc;
            return Task.FromResult(content.TryGetValue(Path.GetFileName(file), out disc) && disc == number);
        };
        Require(DiscFinder.Candidates(folder).Select(Path.GetFileName).SequenceEqual(new[] { "a disc 1.cue", "b.cue", "b.CHD", "a disc 1.bin" }),
            "Unexpected disc candidates: " + String.Join(", ", DiscFinder.Candidates(folder)));

        var settings = Settings.Load(path);
        settings.DiscOne = "";
        settings.DiscTwo = Path.Combine(directory, "gone.cue");
        settings.Save(path);
        using (var launcher = Open(directory))
        {
            Find(launcher, folder, isDisc);
            Require(Field<TextBox>(launcher, "discOne").Text == at("b.CHD") && Field<TextBox>(launcher, "discTwo").Text == at("a disc 1.cue"),
                "The discs beside the launcher were not chosen");
            Require(Field<Label>(launcher, "status").Text == "Found both discs beside the launcher.", "The player is not told");
            Require(Settings.Load(path).DiscOne == "" && Field<Button>(launcher, "save").Enabled, "Found discs must wait for Save or Play");
            Field<Button>(launcher, "save").PerformClick();
            Require(Settings.Load(path).DiscOne == at("b.CHD") && !Field<Button>(launcher, "save").Enabled, "The discs were not saved");
            launcher.Close();
        }
        // Existing choices stay, even with other discs beside the launcher.
        string chosen = Path.Combine(directory, "mine.cue");
        File.WriteAllText(chosen, "");
        settings.DiscOne = settings.DiscTwo = chosen;
        settings.Save(path);
        using (var launcher = Open(directory))
        {
            Find(launcher, folder, isDisc);
            Require(Read(launcher).DiscOne == chosen && Read(launcher).DiscTwo == chosen, "A working choice was replaced");
            launcher.Close();
        }
        // Only one is missing, and the player already changed something else.
        settings.DiscOne = "";
        settings.Save(path);
        using (var launcher = Open(directory))
        {
            Field<NeonSlider>(launcher, "vrHeight").Value = 33;
            Find(launcher, folder, isDisc);
            Require(Read(launcher).DiscOne == at("b.CHD") && Read(launcher).DiscTwo == chosen, "The missing disc was not filled in alone");
            Require(Settings.Load(path).VrHeightCm != 33 && Field<Button>(launcher, "save").Enabled, "Another change was saved without pressing Save");
            launcher.Close();
        }
        settings.Save(path);
        using (var launcher = Open(directory)) // Nothing there: nothing changes.
        {
            Find(launcher, folder, (file, number) => Task.FromResult(false));
            Require(Read(launcher).DiscOne == "" && !Field<Button>(launcher, "save").Enabled, "Something that is not a disc was chosen");
            launcher.Close();
        }
    }

    private static void Find(Launcher launcher, string folder, Func<string, int, Task<bool>> isDisc)
    {
        var search = (Task)typeof(Launcher).GetMethod("FindDiscs", Private).Invoke(launcher, new object[] { folder, isDisc });
        Pump(() => search.IsCompleted, 10, "The search for discs does not end");
        search.Wait();
    }

    private static Process Self(string arguments)
    {
        var process = new Process { StartInfo = GameLaunch.StartInfo(Assembly.GetExecutingAssembly().Location, arguments, ".") };
        process.Start();
        return process;
    }

    private static void Run(Launcher launcher, Process game, string directory)
    {
        SetField(launcher, "log", new StreamWriter(Path.Combine(directory, "game.log")) { AutoFlush = true });
        SetField(launcher, "activeSettings", new Settings());
        SetField(launcher, "game", game);
    }

    private static GodotSession Renderer(Process process, bool recording)
    {
        var session = new GodotSession("", ".");
        SetField(session, "renderer", process);
        SetField(session, "output", process.StandardOutput.ReadToEndAsync());
        SetField(session, "errors", process.StandardError.ReadToEndAsync());
        SetField(session, "recording", recording);
        return session;
    }

    /* Closing the window ends the game and its renderer, and then the launcher. */
    private static void CheckClosing(string directory)
    {
        using (var launcher = Open(directory))
        using (var watchGame = Self("--sleep 60000"))
        using (var watchRenderer = Self("--sleep 60000"))
        {
            Run(launcher, Process.GetProcessById(watchGame.Id), directory);
            SetField(launcher, "godot", Renderer(watchRenderer, false));
            int renderer = watchRenderer.Id;
            var elapsed = Stopwatch.StartNew();
            launcher.Close();
            Require(watchGame.WaitForExit(5000), "Closing the launcher left the game running");
            Require(Process.GetProcesses().All(process => process.Id != renderer), "Closing the launcher left the renderer running");
            Require(launcher.IsDisposed && elapsed.Elapsed.TotalSeconds < 10, "The launcher did not close with the game");
        }
        using (var launcher = Open(directory)) // The instance lock was released.
        {
            SetField(launcher, "validating", true);
            var starting = new GodotSession("", ".");
            SetField(launcher, "godot", starting);
            launcher.Close();
            Require(!launcher.IsDisposed && Field<bool>(launcher, "closeRequested"), "Closing during the start did not wait for it to stop");
            Require((bool)typeof(GodotSession).GetField("cancelled", Private).GetValue(starting), "Closing during the start did not cancel it");
            SetField(launcher, "validating", false);
            launcher.Close();
            Require(launcher.IsDisposed, "The launcher did not close after the start was cancelled");
        }
    }

    /* Codes 0, 1 and 75 (soft reset) end the game without an error message. */
    private static void CheckQuietExit(string directory, int code)
    {
        using (var launcher = Open(directory))
        using (var watch = Self("--exit " + code))
        {
            Run(launcher, watch, directory);
            var play = Field<Button>(launcher, "play");
            Pump(() => Field<Process>(launcher, "game") == null && play.Enabled, 15, "The launcher did not notice that the game ended");
            Require(Field<Label>(launcher, "status").Text == "Game closed. Ready to play again.", "Exit code " + code + " was reported as an error");
            launcher.Close();
        }
    }

    /* Killing the renderer also kills its video encoder, so a recording gets time to be finished. */
    private static void CheckRecordingFinishes(string directory)
    {
        string marker = Path.Combine(directory, "finished");
        Renderer(Self("--finish " + GameLaunch.Quote(marker)), true).Dispose();
        Require(File.Exists(marker), "The renderer was killed before it saved the recording");
        File.Delete(marker);
        Renderer(Self("--finish " + GameLaunch.Quote(marker)), false).Dispose();
        Require(!File.Exists(marker), "The launcher waits for the renderer without a recording");
    }

    private static void CheckRecordFolder(string directory)
    {
        var settings = new Settings { VrRecordVideo = true, VrRecordFolder = Path.Combine(directory, "new", "videos") };
        GameLaunch.PrepareRecordFolder(settings);
        Require(Directory.Exists(settings.VrRecordFolder) && Directory.GetFiles(settings.VrRecordFolder).Length == 0, "The recordings folder was not prepared");
        string file = Path.Combine(directory, "file");
        File.WriteAllText(file, "");
        settings.VrRecordFolder = Path.Combine(file, "videos");
        bool rejected = false;
        try { GameLaunch.PrepareRecordFolder(settings); }
        catch (IOException) { rejected = true; }
        Require(rejected, "An unusable recordings folder was accepted");
    }

    [STAThread]
    public static int Main(string[] args)
    {
        if (args[0] == "--sleep") { System.Threading.Thread.Sleep(Int32.Parse(args[1])); return 0; }
        if (args[0] == "--exit") return Int32.Parse(args[1]);
        if (args[0] == "--finish") { System.Threading.Thread.Sleep(1500); File.WriteAllText(args[1], "done"); return 0; }
        Application.EnableVisualStyles();
        string directory = Path.Combine(Path.GetTempPath(), "reintegral-ui-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        try
        {
            CheckStages(args[0]);
            if (args.Length > 1) Directory.CreateDirectory(args[1]);
            float screen = Neon.Scale;
            foreach (float scale in new[] { 3F, 2F, 1.5F, 1F })
            {
                Neon.Scale = scale;
                CheckWindow(directory, args.Length > 1 ? Path.GetFullPath(args[1]) : null);
            }
            Neon.Scale = screen;
            CheckOldResolution(directory);
            CheckUnpackWindow(args.Length > 1 ? Path.GetFullPath(args[1]) : null);
            CheckSave(directory);
            CheckFindDiscs(directory);
            CheckClosing(directory);
            foreach (int code in new[] { 0, 1, 75 }) CheckQuietExit(directory, code);
            CheckRecordingFinishes(directory);
            CheckRecordFolder(directory);
        }
        finally { Directory.Delete(directory, true); }
        Console.WriteLine("Launcher window at four sizes, start levels, closing, soft reset and recording checks passed.");
        return 0;
    }
}

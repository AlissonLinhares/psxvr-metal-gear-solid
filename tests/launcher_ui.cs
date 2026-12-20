using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using ReIntegral;

/*
 * Checks the launcher window itself, off screen and without starting the game.
 * launcher_ui <config/stages.json> [folder for a picture of each tab]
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
            var tabs = Field<TabControl>(launcher, "tabs");
            Require(tabs.TabPages.Cast<TabPage>().Select(page => page.Text).SequenceEqual(new[] { "Discs and display", "VR", "Extras" }),
                "Unexpected tabs");
            var buttons = All(launcher).OfType<Button>().Select(button => button.Text).ToList();
            Require(buttons.Distinct().OrderBy(text => text).SequenceEqual(new[] { "Browse…", "Play" }), "Unexpected buttons: " + String.Join(", ", buttons));
            Require(All(launcher).OfType<CheckBox>().Select(box => box.Text).OrderBy(text => text, StringComparer.Ordinal).SequenceEqual(new[] {
                "All Weapons and Items", "Cameras can be destroyed with any firearm", "Destroyed cameras make guards investigate",
                "Headshots (enemies only)",
                "Longer vision and attack range for soldiers and cameras, and Metal Gear's range for all enemies. The radar stays the same.",
                "No damage cooldown (enemies only)", "Record gameplay", "Record my voice too",
                "Room-scale: Snake follows you when you step physically",
                "Soldiers are more sensitive to noise: living enemies hear unsuppressed firearms anywhere in the level." }
                .OrderBy(text => text, StringComparer.Ordinal)), "Unexpected checkboxes");
            Require(All(launcher).OfType<RadioButton>().Select(box => box.Text).SequenceEqual(new[] {
                "Nostalgic Experience", "Modern VR Experience" }), "Unexpected experience choices");
            var height = All(launcher).OfType<TrackBar>().Single();
            Require(height.Minimum == -50 && height.Maximum == 50 && height.Value == 12, "Height slider range or saved value is wrong");
            Require(All(launcher).OfType<Label>().Any(label => label.Text == "Height adjustment: +12 cm"), "The height value is not shown");
            height.Value = -3;
            Require(All(launcher).OfType<Label>().Any(label => label.Text == "Height adjustment: -3 cm"), "The shown height does not follow the slider");

            var settings = Read(launcher);
            Require(settings.VrMode && settings.VrPhysicalLenses && !settings.Widescreen && !settings.Fullscreen, "Fixed VR values are wrong");
            Require(settings.DiscOne == "C:\\discs\\one.cue" && settings.Resolution == "1920x1080" && settings.VrTurn == "snap" &&
                settings.Stage == "s13a" && settings.AllWeapons && settings.VrRecordVideo && settings.VrHeightCm == -3, "Kept settings were lost");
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

    /* Nothing may overlap or run past its tab. */
    private static void CheckLayout(TabControl tabs, string pictures, Form window)
    {
        using (var picture = new Bitmap(window.Width, window.Height))
            for (int index = 0; index < tabs.TabCount; ++index)
            {
                tabs.SelectedIndex = index;
                Application.DoEvents();
                var page = tabs.TabPages[index];
                var controls = page.Controls.Cast<Control>().ToList();
                foreach (var control in controls)
                {
                    Require(page.ClientRectangle.Contains(control.Bounds), control.Text + " runs past the tab " + page.Text);
                    foreach (var other in controls)
                        Require(other == control || !other.Bounds.IntersectsWith(control.Bounds), control.Text + " overlaps " + other.Text);
                    if (!(control is GroupBox)) continue;
                    var inside = control.Controls.Cast<Control>().ToList();
                    foreach (var child in inside)
                    {
                        Require(control.DisplayRectangle.Contains(child.Bounds), child.Text + " runs past " + control.Text);
                        foreach (var other in inside)
                            Require(other == child || !other.Bounds.IntersectsWith(child.Bounds), child.Text + " overlaps " + other.Text);
                    }
                }
                if (pictures == null) continue;
                window.DrawToBitmap(picture, new Rectangle(Point.Empty, window.Size));
                picture.Save(Path.Combine(pictures, "launcher-" + (index + 1) + "-" + page.Text.ToLowerInvariant().Replace(' ', '-') + ".png"));
            }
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

    /* Exit code 75 (soft reset) used to restart the game; now it is a normal exit. */
    private static void CheckSoftReset(string directory)
    {
        using (var launcher = Open(directory))
        using (var watch = Self("--exit 75"))
        {
            Run(launcher, watch, directory);
            var play = Field<Button>(launcher, "play");
            Pump(() => Field<Process>(launcher, "game") == null && play.Enabled, 15, "The launcher did not notice that the game ended");
            Require(Field<Label>(launcher, "status").Text == "Game closed. Ready to play again.", "A soft reset was not a normal exit");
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
            CheckWindow(directory, args.Length > 1 ? Path.GetFullPath(args[1]) : null);
            CheckClosing(directory);
            CheckSoftReset(directory);
            CheckRecordingFinishes(directory);
            CheckRecordFolder(directory);
        }
        finally { Directory.Delete(directory, true); }
        Console.WriteLine("Launcher window, start levels, closing, soft reset and recording checks passed.");
        return 0;
    }
}

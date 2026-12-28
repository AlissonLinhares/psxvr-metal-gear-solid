using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Threading.Tasks;
using ReIntegral;

internal static class LauncherModsTest
{
    private const string Manifest = "{\"schema\":1.0,\"id\":\"test.lights\",\"name\":\"Test lights\",\"stages\":{\"s00a\":{\"scene\":\"stages/docks.tscn\",\"original_lighting\":false}}}";

    private static void Require(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }

    private static void Archive(string path, params string[] entries)
    {
        using (var file = File.Create(path))
        using (var archive = new ZipArchive(file, ZipArchiveMode.Create))
            for (int index = 0; index < entries.Length; index += 2)
                using (var writer = new StreamWriter(archive.CreateEntry(entries[index]).Open())) writer.Write(entries[index + 1]);
    }

    private static void Reject(string directory, params string[] entries)
    {
        string zip = Path.Combine(directory, "invalid.zip");
        Archive(zip, entries);
        int count = Directory.GetDirectories(Path.Combine(directory, "mods")).Length;
        bool rejected = false;
        try { ModPackage.Install(zip, directory); }
        catch (InvalidDataException) { rejected = true; }
        Require(rejected, "Accepted invalid archive");
        Require(count == Directory.GetDirectories(Path.Combine(directory, "mods")).Length, "Failed install leaked files");
    }

    private static void CheckPackages(string directory)
    {
        CheckRendererDiagnostics(directory);
        Require(!GodotSession.ProgressMessage("[   0% ] import | Importing Scene...").Contains("0%"),
            "Monolithic GLB import is presented as stalled 0% progress");
        Require(GodotSession.ProgressMessage("[  33% ] reimport | dock_remastered.glb") ==
            "Importing assets (33%) — dock_remastered.glb", "Import file progress was discarded");
        Require(GodotSession.ProgressMessage("\u001b[92m[   1% ] import | Running Custom Script...\u001b[0m") ==
            "Importing scene — Running Custom Script...", "Nested colored import progress was lost");
        Require(StartupProgress.Percentage("Importing scene — Importing Scene... [46s elapsed]") == null,
            "Opaque scene work must animate without a fabricated percentage");
        Require(StartupProgress.Percentage("Preparing mod files: 25 / 100") == 25 &&
            StartupProgress.Percentage("Importing assets (33%) — dock.glb") == 33,
            "Measured file progress did not reach the banner");
        Require(StartupProgress.Percentage("Checking files: 0 / 0") == null &&
            StartupProgress.Percentage("Checking files: 150 / 100") == 100 &&
            StartupProgress.Percentage("Starting Godot scene rendering…") == null,
            "Unknown or changed phases retained a stale progress value");
        Require(GodotSession.ProgressMessage("MGS_LOAD_PROGRESS Disc 1: checking prepared assets 256 / 22739") ==
            "Disc 1: checking prepared assets 256 / 22739", "Renderer verification progress was discarded");
        Require(GodotSession.ProgressMessage("MGS_RENDER_COST frame=300") == null &&
            GodotSession.ProgressMessage("[ DONE ] import") == null, "Ordinary logs replaced loading progress");
        using (var session = new GodotSession("", directory))
        {
            var start = GameLaunch.StartInfo("native.exe", "", directory);
            start.EnvironmentVariables["MGS_GODOT_SCENE_VIEW"] = "0";
            session.Configure(start);
            Require(start.EnvironmentVariables["MGS_GODOT_SCENE_VIEW"] == "1", "Native process never enabled Godot world composition");
            string token = start.EnvironmentVariables["MGS_GODOT_SESSION_TOKEN"];
            Require(token != null && token.Length == 32 && token.All(c => "0123456789abcdef".Contains(c)),
                "Session token is not 128-bit hex");
            var second = GameLaunch.StartInfo("native.exe", "", directory);
            session.Configure(second);
            Require(second.EnvironmentVariables["MGS_GODOT_SESSION_TOKEN"] == token, "Session token changed during configuration");
            using (var other = new GodotSession("", directory)) other.Configure(second);
            Require(second.EnvironmentVariables["MGS_GODOT_SESSION_TOKEN"] != token, "New session reused its predecessor's token");
        }
        string zip = Path.Combine(directory, "mod 日本語.zip");
        Archive(zip, "mod.json", Manifest, "stages/docks.tscn", "authored light");
        var first = ModPackage.Install(zip, directory);
        Require(first.Id == "test.lights" && first.Enabled && first.Name == "Test lights", "Mod metadata missing");
        Require(ModPackage.Install(zip, directory).Package == first.Package, "Same ZIP installed twice");
        string original = ModPackage.Folder(directory, first);
        Require(File.ReadAllText(Path.Combine(original, "stages/docks.tscn")) == "authored light", "ZIP was not installed");
        Archive(zip, "mod.json", Manifest, "stages/docks.tscn", "updated light");
        var updated = ModPackage.Install(zip, directory);
        Require(updated.Package != first.Package, "Updated ZIP reused stale content");
        Require(File.ReadAllText(Path.Combine(original, "stages/docks.tscn")) == "authored light", "Update overwrote previous package");
        Reject(directory, "nested/mod.json", Manifest);
        Reject(directory, "mod.json", "{\"schema\":99,\"id\":\"bad\"}");
        Reject(directory, "mod.json", Manifest);
        foreach (string unsafePath in new[] { "../outside.txt", "/rooted", "C:/rooted", "dir\\..\\escape", "a:stream", "CON.txt", "trailing./file" })
            Reject(directory, "mod.json", Manifest, unsafePath, "escape", "stages/docks.tscn", "light");
        Reject(directory, "mod.json", Manifest, "stages/docks.tscn", "light", "STAGES/DOCKS.TSCN", "duplicate");
        string settingsPath = Path.Combine(directory, "settings.xml");
        first.Enabled = false;
        new Settings { Mods = new List<VisualMod> { first, updated } }.Save(settingsPath);
        var restored = Settings.Load(settingsPath);
        Require(!restored.Mods[0].Enabled && restored.Mods[1].Package == updated.Package, "Mod selections did not persist");
        CheckProject(directory, restored.Mods);
    }

    private static void CheckRendererDiagnostics(string directory)
    {
        string prefix = Path.Combine(directory, "renderer-failure");
        File.WriteAllText(prefix + ".log", "MGS_NATIVE_CONTEXT stage=d00a\n");
        File.WriteAllLines(prefix + ".err", Enumerable.Range(0, 100).Select(index => "error " + index)
            .Concat(new[] { "ERROR: renderer failure after opening cinematic" }));
        var report = new StringWriter();
        RendererSession.WriteDiagnostics(report, "Godot", prefix, unchecked((int)0xc0000005));
        string text = report.ToString();
        Require(text.Contains("0xC0000005") && text.Contains(prefix + ".err") &&
            text.Contains("renderer failure after opening cinematic") && text.Contains("stage=d00a"),
            "Native failure report omitted the renderer exit, logs or final error");
        Require(!text.Contains("error 0\n"), "Renderer failure report copied unbounded log history");
        report = new StringWriter();
        RendererSession.WriteDiagnostics(report, "Godot", prefix, null);
        Require(report.ToString().Contains("stopped by launcher"), "Launcher cleanup was reported as a renderer crash");
        report = new StringWriter();
        RendererSession.WriteDiagnostics(report, "Godot", null, null);
        Require(report.ToString().Contains("not started"), "Unstarted renderer diagnostics were ambiguous");
    }

    // This PC's registry and variables are never read: every case brings its own.
    private static void CheckVrRuntime()
    {
        const string there = @"C:\SteamVR\steamxr_win64.json", gone = @"C:\Gone\runtime.json";
        Func<string, bool> exists = path => path == there;
        Func<string> none = () => null, unread = () => { throw new InvalidOperationException("The registry was read"); };
        Require(VrRuntime.Problem(there, false, unread, exists) == null, "A runtime named by the variable was refused");
        Require(VrRuntime.Problem(gone, false, () => there, exists).EndsWith("XR_RUNTIME_JSON names a file that does not exist: " + gone),
            "The loader never looks further than a wrong variable");
        Require(VrRuntime.Problem(gone, true, () => there, exists) == null, "The loader ignores the variable as administrator");
        foreach (string variable in new[] { null, "" })
        {
            Require(VrRuntime.Problem(variable, false, () => there, exists) == null, "An installed runtime was refused");
            Require(VrRuntime.Problem(variable, false, none, exists) == VrRuntime.Missing, "A PC without VR was not told");
            Require(VrRuntime.Problem(variable, false, () => gone, exists).Contains(gone), "A removed runtime was not told");
        }
        // Not certain: start and see.
        Require(VrRuntime.Problem("runtime.json", false, unread, exists) == null, "A relative name was refused");
        Require(VrRuntime.Problem(null, false, () => @"%ProgramFiles%\runtime.json", exists) == null, "A name with a variable was refused");
        Require(VrRuntime.Problem(null, false, () => { throw new UnauthorizedAccessException(); }, exists) == null, "An unreadable registry was taken for no VR");
        Require(VrRuntime.Missing.Contains("press Play again") && VrRuntime.NotReady.StartsWith("The headset is not ready.\nOpen SteamVR"),
            "The player is not told what to do");
    }

    private static void CheckStall()
    {
        var now = TimeSpan.Zero;
        var stall = new StallTimer(() => now);
        for (int step = 0; step < 100; ++step)
        {
            now += TimeSpan.FromSeconds(170);
            Require(!stall.Stalled, "A slow start that keeps advancing was stopped");
            stall.Progress();
        }
        now += StallTimer.Limit;
        Require(!stall.Stalled, "Stopped before the limit");
        now += TimeSpan.FromSeconds(1);
        Require(stall.Stalled, "A start without progress never ends");
        stall.Progress();
        Require(!stall.Stalled, "Progress did not restart the limit");
        const string log = @"C:\logs\godot.err";
        Require(GodotSession.StartProblem(false, false, false, log) == null, "A start that is going was stopped");
        Require(GodotSession.StartProblem(true, true, true, log) == VrRuntime.NotReady, "The missing headset was not the reason given");
        Require(GodotSession.StartProblem(false, true, false, log).EndsWith("Details: " + log) &&
            GodotSession.StartProblem(false, false, true, log).Contains("stopped responding") &&
            GodotSession.StartProblem(false, false, true, log).EndsWith("Details: " + log), "A failed start lost its log");
    }

    /* This program in the place of Godot: "--headless …" is an import, "--path …" the game. */
    private static int FakeEngine(string[] args)
    {
        string project = args[Array.IndexOf(args, "--path") + 1], settings = Path.Combine(project, "override.cfg");
        if (args[0] == "--headless")
        {
            if (File.Exists(settings)) return 3;
            File.AppendAllText(Path.Combine(project, "imports"), "x");
            if (args.Contains("--script")) File.WriteAllText(Path.Combine(project, ".material-textures-changed"), "[]");
            return 0;
        }
        string text = File.Exists(settings) ? File.ReadAllText(settings) : "";
        if (!text.StartsWith("[xr]") || !text.Contains("openxr/enabled=true") || !text.Contains("openxr/startup_alert=false")) return 4;
        Console.WriteLine(File.Exists(Path.Combine(project, "crash")) ? "MGS_LOAD_PROGRESS one" : "MGS_VR_NOT_READY");
        return 1;
    }

    private static void CheckHeadset(string directory)
    {
        string source = Path.Combine(directory, "source"), assets = Path.Combine(directory, "assets");
        Directory.CreateDirectory(assets);
        Directory.CreateDirectory(Path.Combine(directory, "logs"));
        File.WriteAllText(Path.Combine(assets, "catalog.json"), "{}");
        string project = GodotProject.Prepare(source, directory, new VisualMod[0]);
        // Left by the start of an older launcher.
        File.WriteAllText(Path.Combine(project, "override.cfg"), "[xr]\nopenxr/enabled=true\n");
        var settings = new Settings { VrMode = true };
        Func<string> start = () => {
            var watch = Stopwatch.StartNew();
            using (var session = new GodotSession(typeof(LauncherModsTest).Assembly.Location, source, assets, directory))
                try { session.Start(settings, new Progress<string>()).GetAwaiter().GetResult(); }
                catch (IOException error)
                {
                    Require(watch.Elapsed.TotalSeconds < 20, "The reason was given late");
                    return error.Message;
                }
            throw new InvalidOperationException("Started without a headset");
        };
        Require(start() == VrRuntime.NotReady, "The missing headset did not reach the player");
        Require(File.ReadAllText(Path.Combine(project, "imports")) == "xx" && File.Exists(Path.Combine(project, ".import-complete")),
            "The import did not finish without a headset");
        Require(start() == VrRuntime.NotReady && File.ReadAllText(Path.Combine(project, "imports")) == "xx", "The second start imported again");
        File.WriteAllText(Path.Combine(project, "crash"), "");
        Require(start().StartsWith("The game closed while it was starting."), "Another failure was taken for a missing headset");
    }

    private static void CheckProject(string directory, List<VisualMod> mods)
    {
        string source = Path.Combine(directory, "source");
        Directory.CreateDirectory(Path.Combine(source, ".generated"));
        Directory.CreateDirectory(Path.Combine(source, "mods", "editor-only"));
        File.WriteAllText(Path.Combine(source, "project.godot"), "config_version=5\n[editor_plugins]\nenabled=[\"editor\"]\n[rendering]\n");
        File.WriteAllText(Path.Combine(source, "runtime.gd"), "extends Node");
        File.WriteAllText(Path.Combine(source, "mods", "editor-only", "mod.json"), "do not load");
        foreach (string shader in new[] { "psx.vert.glsl", "psx.frag.glsl", "legacy-debug-font.bin", "SDL_render_debug_font.h" })
            File.WriteAllText(Path.Combine(source, ".generated", shader), "shader");
        string project = GodotProject.Prepare(source, directory, mods);
        Require(File.ReadAllText(Path.Combine(project, ".generated", "legacy-debug-font.bin")) == "shader", "Legacy font missing from runtime cache");
        Require(Directory.GetDirectories(Path.Combine(project, "mods")).Length == 1, "Disabled or editor mods leaked into runtime");
        Require(!File.ReadAllText(Path.Combine(project, "project.godot")).Contains("editor_plugins"), "Editor plugins enabled at runtime");
        Require(File.Exists(GodotProject.Manifests(project, mods).Single()), "Selected manifest missing");
        Require(project == GodotProject.Prepare(source, directory, mods), "Runtime import cache was not reused");
        File.WriteAllText(Path.Combine(source, ".generated", "legacy-debug-font.bin"), "updated font");
        Require(project != GodotProject.Prepare(source, directory, mods), "Font change reused stale runtime cache");
        mods[1].Enabled = false;
        string disabled = GodotProject.Prepare(source, directory, mods);
        Require(!Directory.Exists(Path.Combine(disabled, "mods")), "Disabling all mods still installed their code");
        File.WriteAllText(Path.Combine(source, "runtime.gd"), "changed renderer");
        Require(disabled != GodotProject.Prepare(source, directory, mods), "Source change reused stale runtime");
    }

    private static void CheckPresentation(string log, Settings settings)
    {
        var match = System.Text.RegularExpressions.Regex.Match(log, @"MGS_GODOT_PRESENTATION (.+)");
        Require(match.Success, "Renderer did not report its displayed aspect");
        var presentation = new System.Web.Script.Serialization.JavaScriptSerializer()
            .Deserialize<Dictionary<string, object>>(match.Groups[1].Value);
        string[] dimensions = settings.Resolution.Split('x');
        double width = Int32.Parse(dimensions[0]), height = Int32.Parse(dimensions[1]);
        double aspect = settings.Widescreen ? width / height : 4.0 / 3.0;
        double fittedHeight = Math.Min(height, width / aspect);
        var screen = (System.Collections.IList)presentation["screen"];
        Require(Math.Abs(Convert.ToDouble(presentation["aspect"]) - aspect) < 0.0001 &&
            Math.Abs(Convert.ToDouble(screen[0]) - fittedHeight * aspect) < 0.01 &&
            Math.Abs(Convert.ToDouble(screen[1]) - fittedHeight) < 0.01,
            "Displayed game rectangle did not match the selected aspect");
    }

    private static async Task Boot(string[] args)
    {
        string root = args[1], directory = args[3];
        Directory.CreateDirectory(Path.Combine(directory, "logs"));
        var mod = ModPackage.Install(args[2], directory);
        var settings = new Settings { Mods = new List<VisualMod> { mod }, DiscOne = args[4], DiscTwo = args[5],
            Stage = "s00a", Frames = "900", Resolution = "640x480", Widescreen = false };
        bool widescreenCheck = args[0] == "--widescreen-check";
        bool renderCheck = args[0] == "--render-check" || widescreenCheck;
        bool performanceCheck = args[0] == "--performance-check";
        settings.Widescreen = widescreenCheck || performanceCheck;
        if (renderCheck || performanceCheck)
        {
            settings.Resolution = args[6];
            settings.Frames = "1800";
            settings.DebugOverlay = true;
            settings.Advanced = "--probe dock";
            mod.Enabled = performanceCheck || args.Length == 7;
        }
        if (performanceCheck)
        {
            int frames;
            Require(Int32.TryParse(args[7], out frames) && frames >= 1800 && frames <= 6000,
                "Performance run requires 1800..6000 VSyncs");
            settings.Frames = frames.ToString();
            settings.Advanced += " --cadence-log " + GameLaunch.Quote(Path.Combine(directory, "timing.csv"));
            Environment.SetEnvironmentVariable("MGS_CADENCE_ALL_FRAMES", "1");
            Environment.SetEnvironmentVariable("MGS_GODOT_CAPTURE_FRAME", "0");
            Environment.SetEnvironmentVariable("MGS_GODOT_CAPTURE_EVERY", "0");
            Environment.SetEnvironmentVariable("MGS_GODOT_QUIT_FRAME", "0");
        }
        if (renderCheck)
        {
            Environment.SetEnvironmentVariable("MGS_GODOT_CAPTURE_FRAME", "1200");
            Environment.SetEnvironmentVariable("MGS_GODOT_CAPTURE_EVERY", "0");
            Environment.SetEnvironmentVariable("MGS_GODOT_CAPTURE_WORLD", "1");
            Environment.SetEnvironmentVariable("MGS_GODOT_CAPTURE_FILE", Path.Combine(directory, "render.png"));
        }
        settings.Save(Path.Combine(directory, "settings.xml"));
        using (var session = new GodotSession(root, directory))
        {
            if (renderCheck) session.EnableDiagnosticCapture(1200, Path.Combine(directory, "render.png"), true);
            await session.Start(settings, new Progress<string>(Console.WriteLine));
            var start = GameLaunch.StartInfo(Path.Combine(root, "build/windows-x86-godot/mgs-integral-native.exe"),
                GameLaunch.Arguments(settings, true) + " --frames " + settings.Frames + " " + settings.Advanced +
                    (settings.DebugOverlay ? " --debug-overlay" : ""), directory);
            session.Configure(start);
            using (var game = Process.Start(start))
            {
                var output = game.StandardOutput.ReadToEndAsync();
                var error = game.StandardError.ReadToEndAsync();
                if (!await Task.Run(() => game.WaitForExit(120000)))
                {
                    game.Kill();
                    throw new IOException("Modded disc boot timed out");
                }
                string nativeLog = await output + await error;
                File.WriteAllText(Path.Combine(directory, "logs", "native.log"), nativeLog);
                Require(game.ExitCode == 0, "Modded native runtime failed");
                Require(nativeLog.Contains("[native] stage=s00a"), "Docks were not loaded during the boot check");
                if (settings.Widescreen)
                    Require(nativeLog.Contains(settings.Resolution + " widescreen"), "Selected aspect did not reach the native runtime");
            }
        }
        string latest = Directory.GetFiles(Path.Combine(directory, "logs"), "godot-*.log")
            .Where(path => !path.EndsWith("-import.log")).OrderByDescending(path => path).First();
        Require(File.ReadAllText(latest).Contains("MGS_STAGE_OVERRIDE s00a mod=" + mod.Id) == mod.Enabled,
            "In-game overlay did not match the enabled mod selection");
        Require(!File.ReadAllText(Path.ChangeExtension(latest, ".err")).Contains("ERROR:"), "Renderer reported an error");
        if (renderCheck || performanceCheck)
        {
            string log = File.ReadAllText(latest);
            Require(System.Text.RegularExpressions.Regex.IsMatch(log, @"MGS_WORLD_COMPOSITES [1-9][0-9]*"),
                "The game never composed the modded world into the displayed image");
            if (renderCheck) CheckPresentation(log, settings);
        }
        Console.WriteLine("ZIP selection verified during real Godot/native disc boot.");
    }

    public static int Main(string[] args)
    {
        AppContext.SetSwitch("Switch.System.IO.UseLegacyPathHandling", false);
        AppContext.SetSwitch("Switch.System.IO.BlockLongPaths", false);
        if (args.Length > 2 && (args[0] == "--headless" || args[0] == "--path")) return FakeEngine(args);
        if ((args.Length == 6 && args[0] == "--boot") ||
            (args.Length == 7 && args[0] == "--widescreen-check") ||
            (args.Length == 8 && args[0] == "--performance-check") ||
            (args.Length >= 7 && args[0] == "--render-check" &&
                (args.Length == 7 || (args.Length == 8 && args[7] == "--without-mod"))))
        { Boot(args).GetAwaiter().GetResult(); return 0; }
        string directory = Path.Combine(Path.GetTempPath(), "reintegral-mods-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        try { CheckVrRuntime(); CheckStall(); CheckPackages(directory); CheckHeadset(directory); }
        finally { Directory.Delete(directory, true); }
        Console.WriteLine("Mod ZIP installation, updates, validation, persisted selections, runtime isolation, VR readiness and stall checks passed.");
        return 0;
    }
}

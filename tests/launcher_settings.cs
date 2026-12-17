using System;
using System.IO;
using System.Runtime.InteropServices;
using ReIntegral;

internal static class LauncherSettingsTest
{
    [DllImport("shell32.dll", SetLastError = true)]
    private static extern IntPtr CommandLineToArgvW([MarshalAs(UnmanagedType.LPWStr)] string command, out int count);
    [DllImport("kernel32.dll")]
    private static extern IntPtr LocalFree(IntPtr pointer);

    private static void Require(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }

    private static void Rejected<T>(Action action, string message) where T : Exception
    {
        try { action(); }
        catch (T) { return; }
        throw new InvalidOperationException(message);
    }

    private static void CheckQuoting()
    {
        foreach (string path in new[] { "", "C:\\path with spaces\\disc.cue", "D:\\日本語\\ä\\", "a\"b", "trailing\\\\" })
        {
            int count;
            IntPtr arguments = CommandLineToArgvW("program " + GameLaunch.Quote(path), out count);
            Require(arguments != IntPtr.Zero, "Cannot parse command line");
            try
            {
                Require(count == 2 && Marshal.PtrToStringUni(Marshal.ReadIntPtr(arguments, IntPtr.Size)) == path,
                    "Argument changed during Windows quoting: " + path);
            }
            finally { LocalFree(arguments); }
        }
    }

    private static void CheckSettings(string directory)
    {
        string path = Path.Combine(directory, "settings.xml");
        var value = Settings.Load(path);
        Require(value.Stage == "title" && !value.AllWeapons && !value.VrRecordVideo && !value.VrRecordVoice, "Extras must default off");
        Require(value.VrHeightCm == 0 && value.VrRoomScale && value.VrPhysicalLenses, "VR defaults changed");
        Require(GameLaunch.RecordFolder(value) == GameLaunch.DefaultRecordFolder() &&
            Path.GetFileName(GameLaunch.DefaultRecordFolder()) == "MGS", "Recordings must default to the MGS videos folder");
        Require(!value.GodotLegacyRendering, "Godot must default to full scene rendering");
        Require(value.GodotSharpText, "Godot must default to sharp text");
        Require(!value.TextureCorrection && !value.GeometryPrecision && !value.DepthBuffer,
            "Experimental graphics must default off");
        value.DiscOne = "C:\\日本語\\disc 1.cue";
        value.Stage = "s13a";
        value.VrRecordFolder = "D:\\my videos";
        value.Save(path);
        value.Fullscreen = true;
        value.GodotLegacyRendering = true;
        value.GodotSharpText = false;
        value.TextureCorrection = value.GeometryPrecision = value.DepthBuffer = true;
        value.Save(path);
        var restored = Settings.Load(path);
        Require(restored.DiscOne == value.DiscOne && restored.Stage == "s13a" && restored.Fullscreen &&
            GameLaunch.RecordFolder(restored) == "D:\\my videos",
            "Settings round-trip or replacement failed");
        Require(restored.TextureCorrection && restored.GeometryPrecision && restored.DepthBuffer,
            "Graphics settings did not round-trip");
        Require(restored.GodotLegacyRendering, "Legacy-through-Godot mode did not round-trip");
        Require(!restored.GodotSharpText, "Original pixel font choice did not round-trip");
        Require(Directory.GetFiles(directory, "*.tmp").Length == 0, "Temporary settings file leaked");
        File.WriteAllText(path, "<Settings><Version>99</Version></Settings>");
        Rejected<InvalidDataException>(() => Settings.Load(path), "Unknown settings version accepted");
    }

    private static void CheckArguments()
    {
        Require(!new Settings().Widescreen, "Widescreen must be off by default (original 4:3)");
        var settings = new Settings { Widescreen = true, Fullscreen = true, TextureCorrection = true, GeometryPrecision = true,
            DepthBuffer = true, AllWeapons = true, VrMode = true, Stage = "s00a" };
        string command = GameLaunch.Arguments(settings);
        string godot = GameLaunch.Arguments(settings, true);
        Require(godot.Contains("--resolution " + settings.Resolution) && godot.Contains("--widescreen") && godot.Contains("--vr 1") &&
            !godot.Contains("--texture-correction") && !godot.Contains("--depth-buffer") && !godot.Contains("--fullscreen"),
            "Godot launch received incompatible native display options");
        settings.Widescreen = false;
        Require(!GameLaunch.Arguments(settings, true).Contains("--widescreen"), "Godot ignored original-aspect selection");
        settings.Widescreen = true;
        foreach (string flag in new[] { "--fullscreen", "--widescreen", "--texture-correction", "--geometry-precision", "--depth-buffer",
            "--stage s00a", "--all-weapons 1" })
            Require(command.Contains(flag), "Missing option: " + flag);
        Require(!command.Contains("--start-disc"), "A Disc 1 stage asked for Disc 2");
        Require(GameLaunch.Arguments(new Settings { Stage = "s17a" }).Contains("--stage s17a --start-disc 2"), "A Disc 2 stage starts from Disc 1");
        Require(GameLaunch.Arguments(new Settings { Stage = "not a stage --help" }).EndsWith("--stage title"), "An unknown saved stage reached the game");
        CheckRemovedOptions();
        foreach (string resolution in new[] { "3840x2160", "2560x1920", "0x0", "1920x1080 --help" })
        {
            settings.Resolution = resolution;
            Rejected<ArgumentException>(() => GameLaunch.Arguments(settings), "Invalid resolution accepted");
        }
    }

    /* Options of older launchers may still be on in a settings file: they must do nothing. */
    private static void CheckRemovedOptions()
    {
        var old = new Settings { BonusItems = true, Invulnerable = true, AutoCard = true, FastLoading = true, CodecTurbo = true,
            DebugOverlay = true, MantisMemory = "42", Frames = "600", Advanced = "--fast-loading 1",
            TextPack = "C:\\german.mgslang", VoicePack = "C:\\german.mgslang", VrRecordTas = true };
        Require(GameLaunch.Arguments(old, true) == GameLaunch.Arguments(new Settings(), true), "A removed option still reaches the game");
    }

    private static void CheckDithering(string directory)
    {
        string path = Path.Combine(directory, "dithering.xml");
        File.WriteAllText(path, "<Settings><Version>1</Version></Settings>");
        var settings = Settings.Load(path);
        Require(settings.GodotDithering && settings.GodotDitherScale == 1m,
            "Existing profiles must retain original dithering and pattern size");
        foreach (string scale in new[] { "0.5", "1.0", "1.3", "1.4" })
        {
            File.WriteAllText(path, "<Settings><Version>1</Version><GodotDithering>false</GodotDithering>" +
                "<GodotDitherScale>" + scale + "</GodotDitherScale></Settings>");
            settings = Settings.Load(path);
            settings.Save(path);
            var restored = Settings.Load(path);
            Require(!restored.GodotDithering &&
                restored.GodotDitherScale == Decimal.Parse(scale, System.Globalization.CultureInfo.InvariantCulture),
                "Fractional dithering settings did not persist: " + scale);
        }
        foreach (string scale in new[] { "0", "-1", "0.24", "4.01" })
        {
            File.WriteAllText(path, "<Settings><Version>1</Version><GodotDitherScale>" + scale + "</GodotDitherScale></Settings>");
            Rejected<ArgumentException>(() => Settings.Load(path), "Invalid dither scale accepted: " + scale);
        }
        var culture = System.Threading.Thread.CurrentThread.CurrentCulture;
        try
        {
            System.Threading.Thread.CurrentThread.CurrentCulture = new System.Globalization.CultureInfo("de-DE");
            settings = new Settings { GodotDithering = false, GodotDitherScale = 1.3m };
            var start = GameLaunch.StartInfo("fixture.exe", "", directory);
            start.EnvironmentVariables["MGS_GODOT_DITHERING"] = "1";
            start.EnvironmentVariables["MGS_GODOT_DITHER_SCALE"] = "4.0";
            GameLaunch.ConfigureGodotDithering(start, settings);
            Require(start.EnvironmentVariables["MGS_GODOT_DITHERING"] == "0" &&
                start.EnvironmentVariables["MGS_GODOT_DITHER_SCALE"] == "1.3",
                "Godot launch must override inherited settings using invariant decimal notation");
            Require(!GameLaunch.Arguments(settings).Contains("dither"), "Preserved Legacy must not receive Godot-only switches");
        }
        finally { System.Threading.Thread.CurrentThread.CurrentCulture = culture; }
    }

    public static int Main()
    {
        string directory = Path.Combine(Path.GetTempPath(), "reintegral-settings-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        try { CheckQuoting(); CheckSettings(directory); CheckArguments(); CheckCaptureIsolation(); CheckDithering(directory); }
        finally { Directory.Delete(directory, true); }
        Console.WriteLine("Launcher settings, Windows argument quoting and option checks passed.");
        return 0;
    }

    private static void CheckCaptureIsolation()
    {
        string[] keys = { "MGS_GODOT_CAPTURE_FRAME", "MGS_GODOT_CAPTURE_EVERY", "MGS_GODOT_CAPTURE_FILE",
            "MGS_GODOT_DIAGNOSTIC_CAPTURE", "MGS_GODOT_QUIT_FRAME", "MGS_BASELINE_PROBE" };
        foreach (string key in keys)
        {
            string previous = Environment.GetEnvironmentVariable(key);
            try
            {
                Environment.SetEnvironmentVariable(key, "100");
                var start = GameLaunch.StartInfo("fixture.exe", "", ".");
                Require(!start.EnvironmentVariables.ContainsKey(key), "Normal play inherited " + key);
                Require(start.EnvironmentVariables["MGS_GODOT_PERFORMANCE_RUN"] == "1", "Normal play allows capture");
            }
            finally { Environment.SetEnvironmentVariable(key, previous); }
        }
    }
}

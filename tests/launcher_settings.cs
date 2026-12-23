using System;
using System.IO;
using System.Linq;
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
        Require(value.VrHeightCm == 0 && value.VrRoomScale && value.VrBody && value.VrPhysicalLenses, "VR defaults changed");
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

    /* Snake's body in VR: on by default (older profiles too), saved both ways, and the only value the game gets. */
    private static void CheckBody(string directory)
    {
        string path = Path.Combine(directory, "body.xml");
        File.WriteAllText(path, "<Settings><Version>1</Version><VrRoomScale>false</VrRoomScale></Settings>");
        Require(Settings.Load(path).VrBody, "A profile from before the option lost the body");
        foreach (bool on in new[] { false, true })
        {
            var settings = Settings.Load(path);
            settings.VrBody = on;
            settings.Save(path);
            settings = Settings.Load(path);
            Require(settings.VrBody == on && !settings.VrRoomScale, "The body option did not persist: " + on);
            var start = GameLaunch.StartInfo("fixture.exe", "", directory);
            start.EnvironmentVariables["MGS_VR_BODY"] = on ? "0" : "1";
            GameLaunch.ConfigureBody(start, settings);
            Require(start.EnvironmentVariables["MGS_VR_BODY"] == (on ? "1" : "0"), "The game did not get the body option: " + on);
        }
    }

    public static int Main()
    {
        string directory = Path.Combine(Path.GetTempPath(), "reintegral-settings-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        try
        {
            CheckQuoting(); CheckSettings(directory); CheckArguments(); CheckCaptureIsolation(); CheckDithering(directory);
            CheckExperience(directory);
            CheckBody(directory);
        }
        finally { Directory.Delete(directory, true); }
        Console.WriteLine("Launcher settings, Windows argument quoting and option checks passed.");
        return 0;
    }

    private static readonly string[] ModernVariables = { "MGS_MODERN_HEADSHOT", "MGS_MODERN_NO_DAMAGE_COOLDOWN",
        "MGS_MODERN_ENEMY_RANGE", "MGS_MODERN_HEARING", "MGS_MODERN_CAMERA_ALERT", "MGS_MODERN_CAMERA_ANY_FIREARM" };

    private static Settings Modern(int only)
    {
        return new Settings { VrExperience = "modern", ModernHeadshot = only == 0, ModernNoDamageCooldown = only == 1,
            ModernEnemyRange = only == 2, ModernHearing = only == 3, ModernCameraAlert = only == 4, ModernCameraAnyFirearm = only == 5 };
    }

    private static void RequireExperience(Settings settings, string mode, int mask, string message)
    {
        var environment = GameLaunch.ExperienceEnvironment(settings);
        Require(environment.Count == 7 && environment["MGS_VR_EXPERIENCE"] == mode, message + ": mode");
        for (int i = 0; i < ModernVariables.Length; ++i)
            Require(environment[ModernVariables[i]] == (((mask >> i) & 1) != 0 ? "1" : "0"), message + ": " + ModernVariables[i]);
    }

    /* Nostalgic or Modern VR Experience, and the six Modern switches the game reads from its environment. */
    private static void CheckExperience(string directory)
    {
        var fresh = new Settings();
        Require(fresh.VrExperience == "nostalgic" && !fresh.IsModernExperience, "Nostalgic must be the default experience");
        Require(fresh.ModernHeadshot && fresh.ModernNoDamageCooldown && fresh.ModernEnemyRange && fresh.ModernHearing &&
            fresh.ModernCameraAlert && fresh.ModernCameraAnyFirearm, "Every Modern option must default on");
        RequireExperience(fresh, "nostalgic", 0, "Nostalgic turned a Modern switch on");

        string path = Path.Combine(directory, "experience.xml");
        File.WriteAllText(path, "<Settings><Version>1</Version><VrTurn>snap</VrTurn></Settings>");
        var old = Settings.Load(path);
        Require(!old.IsModernExperience && old.ModernHeadshot && old.ModernCameraAnyFirearm && old.VrTurn == "snap",
            "A profile from before the experience choice must load as Nostalgic with the Modern defaults");

        RequireExperience(new Settings { VrExperience = "modern" }, "modern", 0x3f, "Modern with the defaults");
        for (int i = 0; i < ModernVariables.Length; ++i)
        {
            RequireExperience(Modern(i), "modern", 1 << i, "Modern option " + i + " is not its own switch");
            var nostalgic = Modern(i);
            nostalgic.VrExperience = "nostalgic";
            RequireExperience(nostalgic, "nostalgic", 0, "Nostalgic passed Modern option " + i);
        }
        foreach (string unknown in new[] { "Modern", "MODERN", "", null, "turbo", " modern" })
        {
            var settings = new Settings { VrExperience = unknown };
            Require(!settings.IsModernExperience, "An unknown experience counts as Modern: " + unknown);
            RequireExperience(settings, "nostalgic", 0, "An unknown experience enabled a Modern switch");
        }

        var saved = Modern(3);
        saved.ModernCameraAlert = true;
        saved.Save(path);
        var restored = Settings.Load(path);
        Require(restored.IsModernExperience && restored.ModernHearing && restored.ModernCameraAlert && !restored.ModernHeadshot &&
            !restored.ModernNoDamageCooldown && !restored.ModernEnemyRange && !restored.ModernCameraAnyFirearm,
            "The experience choice did not round-trip");
        Require(!File.ReadAllText(path).Contains("IsModernExperience"), "A derived value was written to settings.xml");
        restored.VrExperience = "nostalgic";
        restored.Save(path);
        restored = Settings.Load(path);
        Require(!restored.IsModernExperience && restored.ModernHearing && restored.ModernCameraAlert && !restored.ModernHeadshot,
            "Choosing Nostalgic lost the Modern options");

        // The launcher's own environment must not leak a switch into the game.
        string[] previous = new string[ModernVariables.Length + 1];
        string[] keys = new[] { "MGS_VR_EXPERIENCE" }.Concat(ModernVariables).ToArray();
        for (int i = 0; i < keys.Length; ++i) previous[i] = Environment.GetEnvironmentVariable(keys[i]);
        try
        {
            Environment.SetEnvironmentVariable("MGS_VR_EXPERIENCE", "modern");
            foreach (string key in ModernVariables) Environment.SetEnvironmentVariable(key, "1");
            var start = GameLaunch.StartInfo("fixture.exe", "", directory);
            GameLaunch.ConfigureExperience(start, new Settings());
            Require(start.EnvironmentVariables["MGS_VR_EXPERIENCE"] == "nostalgic", "An inherited experience reached the game");
            foreach (string key in ModernVariables)
                Require(start.EnvironmentVariables[key] == "0", "An inherited Modern switch reached the game: " + key);
            start = GameLaunch.StartInfo("fixture.exe", "", directory);
            GameLaunch.ConfigureExperience(start, Modern(4));
            Require(start.EnvironmentVariables["MGS_VR_EXPERIENCE"] == "modern" && start.EnvironmentVariables["MGS_MODERN_CAMERA_ALERT"] == "1" &&
                start.EnvironmentVariables["MGS_MODERN_HEARING"] == "0", "Modern switches were not passed to the game");
        }
        finally { for (int i = 0; i < keys.Length; ++i) Environment.SetEnvironmentVariable(keys[i], previous[i]); }

        Require(GameLaunch.ExperienceSummary(Modern(0)) == "Experience modern: MGS_MODERN_HEADSHOT=1 MGS_MODERN_NO_DAMAGE_COOLDOWN=0 " +
            "MGS_MODERN_ENEMY_RANGE=0 MGS_MODERN_HEARING=0 MGS_MODERN_CAMERA_ALERT=0 MGS_MODERN_CAMERA_ANY_FIREARM=0",
            "Unexpected log line: " + GameLaunch.ExperienceSummary(Modern(0)));
        Require(GameLaunch.ExperienceSummary(new Settings()).StartsWith("Experience nostalgic: MGS_MODERN_HEADSHOT=0 "),
            "Unexpected Nostalgic log line");
        Require(GameLaunch.Arguments(new Settings { VrExperience = "modern" }, true) == GameLaunch.Arguments(new Settings(), true),
            "The experience must reach the game through its environment, not its command line");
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

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading.Tasks;

namespace ReIntegral
{
    public static class GameLaunch
    {
        /// <summary>The folder with renderer.json and the programs: beside the launcher, or unpacked from it (PortableRuntime).</summary>
        public static string RuntimeDirectory = AppDomain.CurrentDomain.BaseDirectory;

        public static string Quote(string value)
        {
            var result = new StringBuilder("\"");
            int slashes = 0;
            foreach (char character in value)
            {
                if (character == '\\') { ++slashes; continue; }
                result.Append('\\', character == '"' ? slashes * 2 + 1 : slashes);
                result.Append(character);
                slashes = 0;
            }
            return result.Append('\\', slashes * 2).Append('"').ToString();
        }

        public static string Arguments(Settings settings, bool godot = false, bool nativeGraphics = true)
        {
            DisplaySettings.Validate(settings);
            var stage = StageList.Find(settings.Stage);
            var arguments = new List<string> { "--disc", Quote(settings.DiscOne),
                "--disc-two", Quote(settings.DiscTwo), "--resolution", settings.Resolution,
                "--stage", stage.Id };
            if (stage.Disc == 2) arguments.Add("--start-disc 2");
            if (settings.Widescreen) arguments.Add("--widescreen");
            if (!godot && nativeGraphics && settings.TextureCorrection) arguments.Add("--texture-correction");
            if (!godot && nativeGraphics && settings.GeometryPrecision) arguments.Add("--geometry-precision");
            if (!godot && nativeGraphics && settings.DepthBuffer) arguments.Add("--depth-buffer");
            if (!godot && settings.Fullscreen) arguments.Add("--fullscreen");
            if (settings.AllWeapons) arguments.Add("--all-weapons 1");
            if (godot && settings.VrMode) arguments.Add("--vr 1");
            return String.Join(" ", arguments);
        }

        /// <summary>Where gameplay recordings are saved when no folder was chosen (Videos\MGS).</summary>
        public static string DefaultRecordFolder()
        {
            string videos = Environment.GetFolderPath(Environment.SpecialFolder.MyVideos);
            if (String.IsNullOrEmpty(videos)) videos = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Videos");
            return Path.Combine(videos, "MGS");
        }

        public static string RecordFolder(Settings settings)
        {
            return String.IsNullOrWhiteSpace(settings.VrRecordFolder) ? DefaultRecordFolder() : Path.GetFullPath(settings.VrRecordFolder.Trim());
        }

        /// <summary>Makes sure the recordings can be written before the game starts.</summary>
        public static void PrepareRecordFolder(Settings settings)
        {
            if (!settings.VrRecordVideo) return;
            string folder = RecordFolder(settings);
            try
            {
                Directory.CreateDirectory(folder);
                string probe = Path.Combine(folder, ".write-" + Guid.NewGuid().ToString("N"));
                File.WriteAllText(probe, "");
                File.Delete(probe);
            }
            catch (Exception error)
            {
                throw new IOException("Recordings cannot be saved in " + folder + ". Choose another folder in Extras.\n" + error.Message, error);
            }
        }

        public static ProcessStartInfo StartInfo(string executable, string arguments, string directory)
        {
            var start = new ProcessStartInfo(executable, arguments) {
                WorkingDirectory = directory, UseShellExecute = false, CreateNoWindow = true,
                RedirectStandardOutput = true, RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8
            };
            var diagnostics = new List<string>();
            foreach (string name in start.EnvironmentVariables.Keys)
                if (name.StartsWith("MGS_GODOT_CAPTURE_", StringComparison.OrdinalIgnoreCase) ||
                    name.StartsWith("MGS_BASELINE_", StringComparison.OrdinalIgnoreCase) ||
                    name == "MGS_GODOT_DIAGNOSTIC_CAPTURE" || name == "MGS_GODOT_QUIT_FRAME")
                    diagnostics.Add(name);
            foreach (string name in diagnostics) start.EnvironmentVariables.Remove(name);
            start.EnvironmentVariables["MGS_GODOT_PERFORMANCE_RUN"] = "1";
            return start;
        }

        /// <summary>
        /// The Modern VR Experience switches, as the game reads them (include/mgs_vr_experience.h
        /// in C, OS.get_environment in Godot). Values are already resolved for the chosen mode:
        /// in Nostalgic every feature is "0", whatever its checkbox says.
        /// </summary>
        public static Dictionary<string, string> ExperienceEnvironment(Settings settings)
        {
            bool modern = settings.IsModernExperience;
            return new Dictionary<string, string> {
                { "MGS_VR_EXPERIENCE", modern ? Settings.ModernExperience : Settings.NostalgicExperience },
                { "MGS_MODERN_HEADSHOT", Switch(modern && settings.ModernHeadshot) },
                { "MGS_MODERN_NO_DAMAGE_COOLDOWN", Switch(modern && settings.ModernNoDamageCooldown) },
                { "MGS_MODERN_ENEMY_RANGE", Switch(modern && settings.ModernEnemyRange) },
                { "MGS_MODERN_HEARING", Switch(modern && settings.ModernHearing) },
                { "MGS_MODERN_CAMERA_ALERT", Switch(modern && settings.ModernCameraAlert) },
                { "MGS_MODERN_CAMERA_ANY_FIREARM", Switch(modern && settings.ModernCameraAnyFirearm) },
            };
        }

        private static string Switch(bool on) { return on ? "1" : "0"; }

        /// <summary>Sets every experience variable, replacing any inherited from the launcher's environment.</summary>
        public static void ConfigureExperience(ProcessStartInfo start, Settings settings)
        {
            foreach (var pair in ExperienceEnvironment(settings)) start.EnvironmentVariables[pair.Key] = pair.Value;
        }

        /// <summary>One line for the game log, such as "Experience modern: MGS_MODERN_HEADSHOT=1 …".</summary>
        public static string ExperienceSummary(Settings settings)
        {
            var parts = new List<string>();
            foreach (var pair in ExperienceEnvironment(settings))
                if (pair.Key != "MGS_VR_EXPERIENCE") parts.Add(pair.Key + "=" + pair.Value);
            return "Experience " + (settings.IsModernExperience ? Settings.ModernExperience : Settings.NostalgicExperience) +
                ": " + String.Join(" ", parts);
        }

        /// <summary>Snake's body in the headset (vr_body.gd), replacing any inherited choice.</summary>
        public static void ConfigureBody(ProcessStartInfo start, Settings settings)
        {
            start.EnvironmentVariables["MGS_VR_BODY"] = Switch(settings.VrBody);
        }

        public static void ConfigureGodotDithering(ProcessStartInfo start, Settings settings)
        {
            settings.ValidateDithering();
            start.EnvironmentVariables["MGS_GODOT_DITHERING"] = settings.GodotDithering ? "1" : "0";
            start.EnvironmentVariables["MGS_GODOT_DITHER_SCALE"] = settings.GodotDitherScale.ToString(CultureInfo.InvariantCulture);
        }

        public static async Task ValidateDisc(string executable, string path, int number, string directory)
        {
            if (!File.Exists(path)) throw new FileNotFoundException("Select an existing Disc " + number + " image.", path);
            await ValidateResource(executable, "--check-disc " + number + " " + Quote(Path.GetFullPath(path)),
                "Disc " + number, directory);
        }

        private static async Task ValidateResource(string executable, string arguments, string label, string directory)
        {
            using (var process = Process.Start(StartInfo(executable, arguments, directory)))
            {
                var output = process.StandardOutput.ReadToEndAsync();
                var error = process.StandardError.ReadToEndAsync();
                var complete = Task.WhenAll(output, error);
                if (await Task.WhenAny(complete, Task.Delay(15000)) != complete)
                {
                    process.Kill();
                    process.WaitForExit();
                    throw new IOException(label + " validation timed out. Check that the file is on an accessible local drive.");
                }
                await complete;
                process.WaitForExit();
                if (process.ExitCode != 0)
                    throw new InvalidDataException(label + " could not be validated.\n" + await error + await output);
            }
        }
    }
}

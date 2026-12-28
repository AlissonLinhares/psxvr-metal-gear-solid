using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

namespace ReIntegral
{
    public sealed class GodotSession : IRendererSession
    {
        private const int RecordingGraceMs = 20000;
        private readonly string engineExecutable, projectSource, assetsDirectory, dataDirectory;
        private readonly string sessionToken = RendererSession.NewToken();
        private Process renderer;
        private Task output, errors;
        private string logPrefix;
        private int? rendererExitCode;
        private bool sceneEnabled = true;
        private int captureFrame;
        private string captureFile;
        private bool captureWorld;
        private string videoDirectory;
        private bool recording;
        private volatile bool cancelled;
        public string Port { get; private set; }

        public void EnableDiagnosticCapture(int frame, string path, bool includeWorld)
        {
            if (frame <= 0) throw new ArgumentOutOfRangeException("frame");
            captureFile = Path.GetFullPath(path);
            captureFrame = frame;
            captureWorld = includeWorld;
        }

        public GodotSession(string root, string directory)
            : this(Path.Combine(root, ".tools", "godot-4.8-beta2", "Godot_v4.8-beta2_win64_console.exe"),
                Path.Combine(root, "renderers", "godot", "project"), Path.Combine(root, ".local", "godot-content"), directory)
        {
        }

        public GodotSession(string executable, string project, string assets, string directory)
        {
            engineExecutable = executable;
            projectSource = project;
            assetsDirectory = assets;
            dataDirectory = directory;
        }

        public async Task Start(Settings settings, IProgress<string> progress)
        {
            var startup = Stopwatch.StartNew();
            string executable = engineExecutable;
            string assets = assetsDirectory;
            sceneEnabled = !settings.GodotLegacyRendering;
            if (!File.Exists(executable) || sceneEnabled && !File.Exists(Path.Combine(assets, "catalog.json")))
                throw new FileNotFoundException("This Godot build needs its renderer and prepared disc content. Run tools/prepare-godot-content.ps1 first.");
            IEnumerable<VisualMod> enabledMods = sceneEnabled ? (IEnumerable<VisualMod>)settings.Mods : new VisualMod[0];
            progress.Report(sceneEnabled ? "Preparing enabled mods…" : "Preparing Legacy through Godot…");
            string project = await Task.Run(() => GodotProject.Prepare(
                projectSource, dataDirectory, enabledMods, progress));
            ThrowIfCancelled();
            bool vr = sceneEnabled && settings.VrMode;
            // Importing needs no headset: a file left by an earlier start would open the VR software.
            ConfigureXr(project, false);
            string prefix = Path.Combine(dataDirectory, "logs", "godot-" + DateTime.UtcNow.ToString("yyyyMMdd-HHmmss-fff"));
            logPrefix = prefix;
            string timing = prefix + "-startup.txt";
            File.WriteAllText(timing, "project_ms=" + startup.ElapsedMilliseconds + Environment.NewLine);
            startup.Restart();
            if (!File.Exists(Path.Combine(project, ".import-complete")))
            {
                progress.Report("Importing mod resources…");
                await Import(executable, project, prefix + "-import", progress);
                if (sceneEnabled)
                {
                    await Import(executable, project, prefix + "-materials", progress,
                        "--headless --script res://prepare_material_textures.gd");
                    string[] changed = new JavaScriptSerializer().Deserialize<string[]>(
                        File.ReadAllText(Path.Combine(project, ".material-textures-changed")));
                    if (changed.Length != 0)
                        await Import(executable, project, prefix + "-filtered", progress);
                }
                File.WriteAllText(Path.Combine(project, ".import-complete"), "complete");
            }
            File.AppendAllText(timing, "import_ms=" + startup.ElapsedMilliseconds + Environment.NewLine);
            progress.Report(sceneEnabled ? "Starting Godot scene rendering…" : "Starting Legacy through Godot…");
            Port = RendererSession.ReservePort();
            string ready = prefix + ".ready";
            var start = GameLaunch.StartInfo(executable, "--path " + GameLaunch.Quote(project) +
                " --rendering-driver vulkan --resolution " + settings.Resolution +
                (settings.Fullscreen ? " --fullscreen" : ""), dataDirectory);
            start.EnvironmentVariables["MGS_GODOT_PORT"] = Port;
            start.EnvironmentVariables["MGS_PRESENTATION_MINOR"] = "35";
            start.EnvironmentVariables["MGS_GODOT_SESSION_TOKEN"] = sessionToken;
            start.EnvironmentVariables["MGS_GODOT_READY_FILE"] = ready;
            start.EnvironmentVariables["MGS_GODOT_ASSETS"] = assets;
            start.EnvironmentVariables["MGS_GODOT_SCENE_VIEW"] = sceneEnabled ? "1" : "0";
            start.EnvironmentVariables["MGS_GODOT_PIXEL_FONTS"] = settings.GodotSharpText ? "0" : "1";
            GameLaunch.ConfigureGodotDithering(start, settings);
            // Modern VR Experience switches: the same values the native game receives.
            GameLaunch.ConfigureExperience(start, settings);
            start.EnvironmentVariables["MGS_GODOT_RENDER_SIZE"] = settings.Resolution;
            start.EnvironmentVariables["MGS_GODOT_WIDESCREEN"] = settings.Widescreen ? "1" : "0";
            start.EnvironmentVariables["MGS_GODOT_VR"] = vr ? "1" : "0";
            start.EnvironmentVariables["MGS_VR_MOVE"] = settings.VrMovement ?? "head";
            start.EnvironmentVariables["MGS_VR_TURN"] = settings.VrTurn ?? "smooth";
            start.EnvironmentVariables["MGS_VR_ROOM_SCALE"] = settings.VrRoomScale ? "1" : "0";
            GameLaunch.ConfigureBody(start, settings);
            start.EnvironmentVariables["MGS_VR_LENS"] = settings.VrPhysicalLenses ? "1" : "0";
            start.EnvironmentVariables["MGS_VR_HEIGHT_CM"] = settings.VrHeightCm.ToString(System.Globalization.CultureInfo.InvariantCulture);
            // The world is always at Snake's real size (the old world size option is gone).
            start.EnvironmentVariables.Remove("MGS_VR_WORLD_SIZE");
            // Built-in gameplay video (vr_recorder.gd); the native side writes the game audio there too.
            videoDirectory = GameLaunch.RecordFolder(settings);
            recording = vr && settings.VrRecordVideo;
            start.EnvironmentVariables["MGS_VR_RECORD_DIR"] = videoDirectory;
            start.EnvironmentVariables["MGS_VR_RECORD"] = recording ? "1" : "0";
            // Read by mgs-vr-encoder.exe (started by Godot, inherits this environment).
            start.EnvironmentVariables["MGS_VR_RECORD_VOICE"] = recording && settings.VrRecordVoice ? "1" : "0";
            // Windows Media Foundation encoder built next to the launcher (src/mgs_vr_encoder.c).
            start.EnvironmentVariables["MGS_VR_ENCODER"] = Path.Combine(GameLaunch.RuntimeDirectory, "mgs-vr-encoder.exe");
            start.EnvironmentVariables["MGS_GODOT_MODS"] = new JavaScriptSerializer().Serialize(GodotProject.Manifests(project, enabledMods));
            start.EnvironmentVariables.Remove("MGS_GODOT_PROFILE");
            if (captureFrame > 0)
            {
                start.EnvironmentVariables["MGS_GODOT_PERFORMANCE_RUN"] = "0";
                start.EnvironmentVariables["MGS_GODOT_DIAGNOSTIC_CAPTURE"] = "1";
                start.EnvironmentVariables["MGS_GODOT_CAPTURE_FRAME"] = captureFrame.ToString(System.Globalization.CultureInfo.InvariantCulture);
                start.EnvironmentVariables["MGS_GODOT_CAPTURE_FILE"] = captureFile;
                start.EnvironmentVariables["MGS_GODOT_CAPTURE_WORLD"] = captureWorld ? "1" : "0";
            }
            // Display settings belong to the launcher: without this port the game hides its Display page.
            start.EnvironmentVariables.Remove("MGS_SETTINGS_PORT");
            ConfigureXr(project, vr);
            bool headsetMissing = false;
            var stall = new StallTimer();
            var elapsed = Stopwatch.StartNew();
            renderer = Process.Start(start);
            output = RendererSession.CopyLog(renderer.StandardOutput, prefix + ".log", line => {
                stall.Progress();
                if (line == VrRuntime.NotReadyLine) Volatile.Write(ref headsetMissing, true);
                ReportProgress(line, progress);
            });
            errors = RendererSession.CopyLog(renderer.StandardError, prefix + ".err", line => stall.Progress());
            while (!File.Exists(ready))
            {
                ThrowIfCancelled();
                bool exited = renderer.HasExited;
                if (exited) await Task.WhenAny(output, Task.Delay(2000)); // Its last lines may say why.
                string problem = StartProblem(Volatile.Read(ref headsetMissing), exited, stall.Stalled, prefix + ".err");
                if (problem != null) throw new IOException(problem);
                await Task.Delay(100);
            }
            File.AppendAllText(timing, "renderer_ms=" + elapsed.ElapsedMilliseconds + Environment.NewLine);
        }

        /// <summary>Why the start has to stop, for the player; null while it is still going.</summary>
        internal static string StartProblem(bool headsetMissing, bool exited, bool stalled, string log)
        {
            if (headsetMissing) return VrRuntime.NotReady;
            if (exited) return "The game closed while it was starting. Press Play to try again.\nDetails: " + log;
            if (stalled) return Stuck("The game stopped responding while it was starting.", log);
            return null;
        }

        private static string Stuck(string what, string log)
        {
            return what + "\nClose other programs and press Play again.\nDetails: " + log;
        }

        internal static string ProgressMessage(string line)
        {
            line = Regex.Replace(line, @"\x1b\[[0-9;]*m", "");
            const string prefix = "MGS_LOAD_PROGRESS ";
            if (line.StartsWith(prefix, StringComparison.Ordinal)) return line.Substring(prefix.Length);
            var match = Regex.Match(line, @"^\[\s*(\d+)%\s*\]\s+(\w+)\s*\|\s*(.+)$");
            if (!match.Success) return null;
            string phase;
            switch (match.Groups[2].Value)
            {
                case "import": return "Importing scene — " + match.Groups[3].Value;
                case "reimport": phase = "Importing assets"; break;
                case "first_scan_filesystem":
                case "_update_scan_actions": phase = "Scanning resources"; break;
                case "update_scripts_classes": phase = "Registering scripts"; break;
                case "loading_editor_layout": phase = "Finishing import"; break;
                default: return null;
            }
            return phase + " (" + match.Groups[1].Value + "%) — " + match.Groups[3].Value;
        }

        private static void ReportProgress(string line, IProgress<string> progress)
        {
            string message = ProgressMessage(line);
            if (message != null) progress.Report(message);
        }

        private async Task Import(string executable, string project, string prefix, IProgress<string> progress,
            string arguments = "--headless --editor --import")
        {
            using (var process = Process.Start(GameLaunch.StartInfo(executable,
                arguments + " --path " + GameLaunch.Quote(project), project)))
            {
                string current = "Starting mod resource import…";
                var elapsed = Stopwatch.StartNew();
                var stall = new StallTimer();
                var logs = Task.WhenAll(RendererSession.CopyLog(process.StandardOutput, prefix + ".log", line =>
                    {
                        stall.Progress();
                        string message = ProgressMessage(line);
                        if (message != null) { current = message; progress.Report(message); }
                    }),
                    RendererSession.CopyLog(process.StandardError, prefix + ".err", line => stall.Progress()));
                try
                {
                    while (await Task.WhenAny(logs, Task.Delay(1000)) != logs)
                    {
                        ThrowIfCancelled();
                        if (stall.Stalled)
                            throw new IOException(Stuck("The game files stopped being prepared.", prefix + ".err"));
                        progress.Report(current + " [" + elapsed.Elapsed.TotalSeconds.ToString("0") + "s elapsed]");
                    }
                    await logs;
                    process.WaitForExit();
                    if (process.ExitCode != 0 || Regex.IsMatch(File.ReadAllText(prefix + ".err"), @"(?m)^(SCRIPT ERROR:|ERROR:)"))
                        throw new InvalidDataException("Mod resources could not be imported. See " + prefix + ".err");
                }
                finally
                {
                    if (!process.HasExited) process.Kill();
                    process.WaitForExit();
                }
            }
        }

        // OpenXR and multiview shaders must be enabled before Godot creates its renderer,
        // so VR launches add them through the prepared project's override.cfg.
        private static void ConfigureXr(string project, bool enabled)
        {
            string path = Path.Combine(project, "override.cfg");
            if (!enabled)
            {
                if (File.Exists(path)) File.Delete(path);
                return;
            }
            File.WriteAllText(path, "[xr]" + Environment.NewLine + Environment.NewLine +
                "openxr/enabled=true" + Environment.NewLine +
                // The launcher tells the player instead (VrRuntime.NotReady).
                "openxr/startup_alert=false" + Environment.NewLine + "shaders/enabled=true" + Environment.NewLine +
                // Stage: floor-level tracking, so the player's real height matches the game floor.
                "openxr/reference_space=1" + Environment.NewLine);
        }

        public void Configure(ProcessStartInfo start)
        {
            start.EnvironmentVariables["MGS_GODOT_PORT"] = Port;
            start.EnvironmentVariables["MGS_PRESENTATION_MINOR"] = "35";
            start.EnvironmentVariables["MGS_GODOT_SESSION_TOKEN"] = sessionToken;
            start.EnvironmentVariables["MGS_GODOT_SCENE_VIEW"] = sceneEnabled ? "1" : "0";
            if (videoDirectory != null) start.EnvironmentVariables["MGS_VR_RECORD_DIR"] = videoDirectory;
            // The native freeze watchdog also dumps the renderer's threads.
            if (renderer != null) start.EnvironmentVariables["MGS_GODOT_PID"] = renderer.Id.ToString(System.Globalization.CultureInfo.InvariantCulture);
        }

        public void Cancel()
        {
            cancelled = true;
        }

        private void ThrowIfCancelled()
        {
            if (cancelled) throw new OperationCanceledException();
        }

        public void Dispose()
        {
            StopRenderer();
        }

        public void WriteDiagnostics(TextWriter writer)
        {
            RendererSession.WriteDiagnostics(writer, "Godot", logPrefix, rendererExitCode);
        }

        private void StopRenderer()
        {
            if (renderer == null) return;
            // The renderer quits by itself once the native game is gone. Killing it also kills the
            // video encoder it started, which cuts off the last recording: give that time to finish.
            if (recording && !cancelled) renderer.WaitForExit(RecordingGraceMs);
            if (renderer.HasExited) rendererExitCode = renderer.ExitCode;
            else renderer.Kill();
            renderer.WaitForExit();
            renderer.Dispose();
            renderer = null;
            Task.WaitAll(output, errors);
        }
    }
}

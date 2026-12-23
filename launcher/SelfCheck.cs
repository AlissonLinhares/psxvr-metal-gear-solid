using System;
using System.Diagnostics;
using System.IO;
using System.Text;

namespace ReIntegral
{
    /// <summary>
    /// psxvr_mgs.exe --self-check (folder) (report file): unpacks to that folder instead of the player's and
    /// starts each program only to ask for its version. No window, no game, no headset.
    /// </summary>
    public static class SelfCheck
    {
        public static int Run(string root, string reportPath)
        {
            var report = new StringBuilder();
            int failures = 0;
            var watch = Stopwatch.StartNew();
            try
            {
                using (var runtime = PortableRuntime.Open(typeof(SelfCheck).Assembly.Location, Path.GetFullPath(root)))
                {
                    report.AppendLine("version " + BuildInfo.Version);
                    report.AppendLine("runtime " + runtime.Directory);
                    report.AppendLine((runtime.Unpacked ? "unpacked in " : "ready in ") + watch.ElapsedMilliseconds + " ms");
                    var renderer = RendererPackage.Read(Path.Combine(runtime.Directory, "renderer.json"));
                    renderer.RequireAvailable();
                    report.AppendLine("ok renderer " + renderer.Id);
                    report.AppendLine("content " + renderer.GodotAssets);
                    failures += Ask(report, renderer.Executable, "--version");
                    failures += Ask(report, renderer.GodotExecutable, "--headless --version");
                    failures += Ask(report, PlayerContent.ConverterPath(runtime.Directory), "--help");
                    foreach (string name in new[] { "mgs-vr-encoder.exe", "mgs-chd-reader.exe", "licenses" })
                    {
                        string path = Path.Combine(runtime.Directory, name);
                        bool found = File.Exists(path) || System.IO.Directory.Exists(path);
                        if (!found) ++failures;
                        report.AppendLine((found ? "ok " : "MISSING ") + name);
                    }
                }
            }
            catch (Exception error)
            {
                ++failures;
                report.AppendLine("FAILED " + error.Message);
            }
            report.AppendLine(failures == 0 ? "passed" : failures + " problems");
            File.WriteAllText(reportPath, report.ToString());
            return failures == 0 ? 0 : 1;
        }

        private static int Ask(StringBuilder report, string program, string argument)
        {
            using (var process = Process.Start(GameLaunch.StartInfo(program, argument, Path.GetDirectoryName(program))))
            {
                var output = process.StandardOutput.ReadToEndAsync();
                var errors = process.StandardError.ReadToEndAsync();
                bool ended = process.WaitForExit(60000);
                if (!ended) process.Kill();
                string answer = (output.Result + errors.Result).Trim();
                bool passed = ended && process.ExitCode == 0;
                report.AppendLine((passed ? "ok " : "FAILED ") + Path.GetFileName(program) + ": " + answer.Split('\n')[0].Trim());
                return passed ? 0 : 1;
            }
        }
    }
}

using System;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

namespace ReIntegral
{
    /// <summary>
    /// The models, textures and scenes of the VR renderer. They come from the player's own discs and are
    /// never shipped: the first Play converts them once (tools/prepare_player_content.py).
    /// </summary>
    public static class PlayerContent
    {
        private const string Converter = "content-converter", Reader = "mgs-chd-reader.exe";

        public static string ConverterPath(string runtime) { return Path.Combine(runtime, Converter, Converter + ".exe"); }

        /// <summary>Disc 2 is beside Disc 1, where the renderer looks for it (content_catalog.gd).</summary>
        public static bool IsReady(string assets)
        {
            return File.Exists(Path.Combine(assets, "catalog.json")) && File.Exists(Path.Combine(assets + "-disc2", "catalog.json"));
        }

        public static async Task Prepare(string runtime, string assets, Settings settings, IProgress<string> progress, Func<bool> cancelled)
        {
            string program = ConverterPath(runtime);
            if (!File.Exists(program)) return; // A development build: its content is prepared by tools/setup.ps1.
            string arguments = "--stop-with-input --disc-one " + GameLaunch.Quote(settings.DiscOne) + " --disc-two " + GameLaunch.Quote(settings.DiscTwo) +
                " --chd-reader " + GameLaunch.Quote(Path.Combine(runtime, Reader)) + " --output " + GameLaunch.Quote(Path.GetDirectoryName(assets));
            var start = GameLaunch.StartInfo(program, arguments, runtime);
            start.RedirectStandardInput = true; // Closing it, or this launcher ending, stops the converter.
            start.StandardOutputEncoding = start.StandardErrorEncoding = Encoding.UTF8;
            string problem = "";
            using (var process = new Process { StartInfo = start })
            {
                process.OutputDataReceived += (sender, args) => {
                    var step = Regex.Match(args.Data ?? "", @"^MGS_CONTENT_PROGRESS (\d+) ");
                    if (step.Success) progress.Report("Preparing your discs, only this once (" + step.Groups[1].Value + "%)");
                };
                process.ErrorDataReceived += (sender, args) => { if (!String.IsNullOrWhiteSpace(args.Data)) problem = args.Data; };
                process.Start();
                process.BeginOutputReadLine();
                process.BeginErrorReadLine();
                bool stopped = false;
                while (!process.WaitForExit(0))
                {
                    if (cancelled() && !stopped)
                    {
                        stopped = true;
                        process.StandardInput.Close();
                    }
                    await Task.Delay(100);
                }
                process.WaitForExit(); // The rest of its output.
                if (stopped) throw new OperationCanceledException();
                if (process.ExitCode != 0)
                    throw new InvalidDataException("Your discs could not be prepared.\n" + problem);
            }
        }
    }
}

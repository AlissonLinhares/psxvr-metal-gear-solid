using System;
using System.Diagnostics;
using System.IO;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace ReIntegral
{
    public sealed partial class Launcher
    {
        private bool closeRequested;
        // The renderer finishing after the game ended (it may still be saving the last recording).
        private Task stoppingRenderer = Task.FromResult(0);

        private async Task Play()
        {
            SetBusy(true);
            ShowStartupProgress("Validating your discs…");
            try
            {
                var settings = ReadSettings();
                activeRenderer = SelectedRenderer;
                activeRenderer.RequireAvailable();
                string executable = activeRenderer.Executable;
                activeArguments = activeRenderer.Arguments(settings);
                activeSettings = settings;
                await GameLaunch.ValidateDisc(executable, settings.DiscOne, 1, dataDirectory);
                await GameLaunch.ValidateDisc(executable, settings.DiscTwo, 2, dataDirectory);
                GameLaunch.PrepareRecordFolder(settings);
                SaveSettings(settings);
                // Before the conversion, which takes minutes.
                if (activeRenderer.IsGodot && settings.VrMode) VrRuntime.Require();
                if (activeRenderer.IsGodot && !PlayerContent.IsReady(activeRenderer.GodotAssets))
                    await PlayerContent.Prepare(GameLaunch.RuntimeDirectory, activeRenderer.GodotAssets, settings,
                        BeginStartupProgress("Preparing your discs…"), () => closeRequested);
                activeRenderer.RequireAvailable(settings);
                await StartGame();
            }
            catch (OperationCanceledException) { status.Text = "Start cancelled."; }
            catch (Exception error)
            {
                status.Text = "Setup needs attention.";
                if (!closeRequested) ShowError(error.Message);
            }
            finally
            {
                FinishStartupProgress();
                SetBusy(false);
                if (closeRequested) BeginInvoke(new Action(Close));
            }
        }

        private void SetBusy(bool busy)
        {
            validating = busy;
            play.Enabled = !busy && game == null;
            tabs.Enabled = !busy && game == null;
            ShowSaveState();
        }

        private async Task StartGame()
        {
            var progress = BeginStartupProgress("Starting renderer…");
            try
            {
                ThrowIfClosing();
                if (activeRenderer.IsGodot)
                    godot = new GodotSession(activeRenderer.GodotExecutable, activeRenderer.GodotProject, activeRenderer.GodotAssets, dataDirectory);
                else if (activeRenderer.IsCompanion) godot = new PresentationSession(activeRenderer, dataDirectory);
                if (godot != null) await godot.Start(activeSettings, progress);
                ThrowIfClosing();
                StartNativeGame();
            }
            catch
            {
                StopGodot();
                throw;
            }
            finally { FinishStartupProgress(); }
        }

        private void ThrowIfClosing()
        {
            if (closeRequested) throw new OperationCanceledException();
        }

        private void StopGodot()
        {
            if (godot == null) return;
            godot.Dispose();
            godot = null;
        }

        private void StartNativeGame()
        {
            logPath = Path.Combine(dataDirectory, "logs", DateTime.UtcNow.ToString("yyyyMMdd-HHmmss-fff") + ".log");
            log = new StreamWriter(logPath, true) { AutoFlush = true };
            log.WriteLine("psxvr_mgs " + BuildInfo.Version + " (" + BuildInfo.Commit + ")");
            log.WriteLine("Renderer " + activeRenderer.Id + " — " + activeRenderer.Executable);
            log.WriteLine(activeArguments);
            log.WriteLine(GameLaunch.ExperienceSummary(activeSettings));
            game = new Process { StartInfo = GameLaunch.StartInfo(activeRenderer.Executable, activeArguments, dataDirectory) };
            game.StartInfo.EnvironmentVariables["REI_CODEC_TURBO"] = "0";
            GameLaunch.ConfigureExperience(game.StartInfo, activeSettings);
            if (godot != null) godot.Configure(game.StartInfo);
            game.OutputDataReceived += WriteLog;
            game.ErrorDataReceived += WriteLog;
            try { game.Start(); }
            catch { game.Dispose(); game = null; CloseLog(); throw; }
            game.BeginOutputReadLine();
            game.BeginErrorReadLine();
            status.Text = "Game running. Closing this window also closes the game.";
        }

        private void WriteLog(object sender, DataReceivedEventArgs args)
        {
            if (args.Data != null) lock (logLock) if (log != null) log.WriteLine(args.Data);
        }

        private void CloseLog()
        {
            lock (logLock)
            {
                if (log != null) log.Dispose();
                log = null;
            }
        }

        private async void TickGame(object sender, EventArgs args)
        {
            if (game == null || !game.HasExited) return;
            game.WaitForExit();
            int code = game.ExitCode;
            // 75 is the original soft reset (all shoulder buttons with Start and Select): a normal exit.
            bool failed = code != 0 && code != 75;
            // 1 also ends ordinary sessions, so it only goes to the log, with the renderer's diagnostics.
            bool showError = failed && code != 1;
            log.WriteLine("Native process exited with code " + code + " (0x" + code.ToString("X8") + ").");
            game.Dispose(); game = null;
            SetBusy(true);
            if (activeSettings.VrRecordVideo) status.Text = "Saving the recording…";
            try
            {
                var session = godot;
                godot = null;
                if (session != null)
                {
                    stoppingRenderer = Task.Run(() => session.Dispose());
                    await stoppingRenderer;
                    if (log == null) return; // The window was closed meanwhile.
                    if (failed) session.WriteDiagnostics(log);
                }
            }
            catch (Exception error) { ShowError(error.Message); }
            finally
            {
                CloseLog();
                SetBusy(false);
            }
            status.Text = showError ? "Game exited with code " + code + "." : "Game closed. Ready to play again.";
            if (showError) ShowError("The game exited with code " + code + ".\nDetails: " + logPath, MessageBoxIcon.Warning);
        }

        /* Closing the window closes the game and its renderer too. */
        private void ClosingLauncher(object sender, FormClosingEventArgs args)
        {
            if (validating && stoppingRenderer.IsCompleted)
            {
                // Still starting: stop that first. Play closes the window when it has unwound.
                closeRequested = true;
                if (godot != null) godot.Cancel();
                status.Text = "Closing…";
                args.Cancel = true;
                return;
            }
            timer.Stop();
            Hide();
            try { StopGame(); }
            catch (Exception error) { MessageBox.Show(error.Message, Title, MessageBoxButtons.OK, MessageBoxIcon.Error); }
        }

        private void StopGame()
        {
            try
            {
                if (game == null) return;
                try { if (!game.HasExited) game.Kill(); }
                catch (InvalidOperationException) { } // It exited between the two calls.
                game.WaitForExit();
                log.WriteLine("The launcher was closed: game stopped.");
                game.Dispose();
                game = null;
            }
            finally
            {
                StopGodot();
                stoppingRenderer.Wait();
                CloseLog();
            }
        }
    }
}

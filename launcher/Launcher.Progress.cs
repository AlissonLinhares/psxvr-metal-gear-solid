using System;

namespace ReIntegral
{
    public sealed partial class Launcher
    {
        private readonly NeonProgress startupBar = new NeonProgress();
        private int startupGeneration;
        private bool startupActive;

        private void ShowStartupProgress(string message)
        {
            status.Text = message;
            startupBar.Percentage = StartupProgress.Percentage(message);
            startupBar.Visible = true;
        }

        private IProgress<string> BeginStartupProgress(string message)
        {
            int generation = ++startupGeneration;
            startupActive = true;
            ShowStartupProgress(message);
            return new Progress<string>(update => {
                if (generation != startupGeneration) return;
                if (startupActive) ShowStartupProgress(update);
            });
        }

        private void FinishStartupProgress()
        {
            startupActive = false;
            startupBar.Visible = false;
        }
    }
}

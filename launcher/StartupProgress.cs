using System;
using System.Diagnostics;
using System.Text.RegularExpressions;
using System.Threading;

namespace ReIntegral
{
    internal static class StartupProgress
    {
        internal static int? Percentage(string message)
        {
            var percent = Regex.Match(message, @"^[^—()]+\((\d+)%\)");
            int value;
            if (percent.Success && Int32.TryParse(percent.Groups[1].Value, out value))
                return Math.Min(100, Math.Max(0, value));
            var counts = Regex.Match(message, @"\b(\d+)\s*/\s*(\d+)\b");
            long completed, total;
            if (counts.Success && Int64.TryParse(counts.Groups[1].Value, out completed) &&
                Int64.TryParse(counts.Groups[2].Value, out total) && total > 0)
                return (int)Math.Min(100, 100.0 * completed / total);
            return null;
        }
    }

    /// <summary>
    /// Gives up on a program only when it has shown no sign of progress for a while, however long it
    /// takes in total: a slow PC keeps going, a stuck one does not wait for ever.
    /// </summary>
    internal sealed class StallTimer
    {
        /// <summary>
        /// Longer than any silent part of a start. The longest ones (opening Godot and the headset, the
        /// models of the interface, the first shaders) take up to five seconds on a fast PC.
        /// </summary>
        internal static readonly TimeSpan Limit = TimeSpan.FromSeconds(180);
        private readonly Func<TimeSpan> clock;
        private long last;

        internal StallTimer(Func<TimeSpan> time = null)
        {
            var running = Stopwatch.StartNew();
            clock = time ?? (() => running.Elapsed);
            Progress();
        }

        /// <summary>Called from the threads that read the program's output.</summary>
        internal void Progress() { Interlocked.Exchange(ref last, clock().Ticks); }

        internal bool Stalled { get { return clock().Ticks - Interlocked.Read(ref last) > Limit.Ticks; } }
    }
}

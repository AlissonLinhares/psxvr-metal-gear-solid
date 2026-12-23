using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace ReIntegral
{
    /// <summary>A problem with the files packed in the launcher, worded for the player.</summary>
    public sealed class PortableRuntimeException : Exception
    {
        public PortableRuntimeException(string message, Exception cause = null) : base(message, cause) { }
    }

    /// <summary>
    /// The runtime files of the single-file launcher. tools/package_portable.py appends a ZIP to
    /// psxvr_mgs.exe, followed by a footer: "PSXVRPK1", offset and length (64-bit) and the SHA-256
    /// of the ZIP. They are unpacked once to runtime\(start of the hash) and used from there. A
    /// launcher without a ZIP (a development build) uses the files beside it.
    /// </summary>
    public sealed class PortableRuntime : IDisposable
    {
        public const string Magic = "PSXVRPK1", FileList = "payload.list";
        private const int FooterSize = 8 + 8 + 8 + 32;
        private const string InUse = ".in-use", Staging = ".unpack-", Old = ".old-";
        private const long SpareBytes = 64L * 1024 * 1024;
        private readonly FileStream inUse;

        public string Directory { get; private set; }
        /// <summary>Whether this start unpacked the files, instead of finding them ready.</summary>
        public bool Unpacked { get; private set; }

        private PortableRuntime(string directory, bool unpacked, bool packed)
        {
            Directory = directory;
            Unpacked = unpacked;
            // Held open so that another version of the launcher does not remove this folder.
            if (packed) inUse = new FileStream(Path.Combine(directory, InUse), FileMode.OpenOrCreate, FileAccess.Read, FileShare.ReadWrite);
        }

        public void Dispose() { if (inUse != null) inUse.Dispose(); }

        private sealed class Package
        {
            public long Offset, Length;
            public byte[] Hash;
            public string Key { get { return BitConverter.ToString(Hash, 0, 8).Replace("-", "").ToLowerInvariant(); } }
        }

        /// <summary>Opens the runtime, with a small progress window if it has to be unpacked. Null if the player closes it.</summary>
        public static PortableRuntime OpenWithWindow(string root)
        {
            string launcher = typeof(PortableRuntime).Assembly.Location;
            var package = ReadFooter(launcher);
            if (package == null) return Beside(launcher);
            string directory = Path.Combine(root, "runtime", package.Key);
            if (IsComplete(directory)) return Finish(directory, false);
            using (var window = new UnpackWindow((progress, cancelled) => Unpack(launcher, package, directory, progress, cancelled)))
            {
                Application.Run(window);
                if (window.Error is OperationCanceledException) return null;
                if (window.Error != null) throw Explain(window.Error, root);
            }
            return Finish(directory, true);
        }

        /// <summary>Opens the runtime of a launcher file, without a window.</summary>
        public static PortableRuntime Open(string launcher, string root)
        {
            var package = ReadFooter(launcher);
            if (package == null) return Beside(launcher);
            string directory = Path.Combine(root, "runtime", package.Key);
            if (IsComplete(directory)) return Finish(directory, false);
            try { Unpack(launcher, package, directory, null, () => false); }
            catch (Exception error) { throw Explain(error, root); }
            return Finish(directory, true);
        }

        private static PortableRuntime Beside(string launcher)
        {
            string directory = Path.GetDirectoryName(Path.GetFullPath(launcher));
            // A copy cut short has lost the footer at its end.
            if (!File.Exists(Path.Combine(directory, "renderer.json")))
                throw new PortableRuntimeException("This copy of psxvr_mgs.exe is incomplete. Copy the whole file again.");
            return new PortableRuntime(directory, false, false);
        }

        private static PortableRuntime Finish(string directory, bool unpacked)
        {
            var runtime = new PortableRuntime(directory, unpacked, true);
            Task.Run(() => RemoveUnused(Path.GetDirectoryName(directory), Path.GetFileName(directory)));
            return runtime;
        }

        private static PortableRuntimeException Explain(Exception error, string root)
        {
            var known = error as PortableRuntimeException;
            if (known != null) return known;
            if (error is IOException || error is UnauthorizedAccessException || error is InvalidDataException || error is NotSupportedException)
                return new PortableRuntimeException("The game files could not be unpacked to " + root + ".\n" + error.Message, error);
            return new PortableRuntimeException("The game files could not be unpacked.\n" + error, error);
        }

        private static Package ReadFooter(string launcher)
        {
            using (var file = new FileStream(launcher, FileMode.Open, FileAccess.Read, FileShare.Read))
            {
                if (file.Length < FooterSize) return null;
                file.Seek(-FooterSize, SeekOrigin.End);
                var footer = new BinaryReader(file).ReadBytes(FooterSize);
                if (Encoding.ASCII.GetString(footer, 0, 8) != Magic) return null;
                var package = new Package { Offset = BitConverter.ToInt64(footer, 8), Length = BitConverter.ToInt64(footer, 16),
                    Hash = footer.Skip(24).ToArray() };
                if (package.Offset <= 0 || package.Length <= 0 || package.Offset > file.Length || package.Length != file.Length - FooterSize - package.Offset)
                    throw Damaged();
                return package;
            }
        }

        private static PortableRuntimeException Damaged()
        {
            return new PortableRuntimeException("This copy of psxvr_mgs.exe is damaged. Copy or download it again.");
        }

        /// <summary>Whether every packed file is there with its size. The hash was checked when they were unpacked.</summary>
        private static bool IsComplete(string directory)
        {
            string list = Path.Combine(directory, FileList);
            if (!File.Exists(list)) return false;
            foreach (string line in File.ReadAllLines(list, Encoding.UTF8))
            {
                int space = line.IndexOf(' ');
                long size;
                if (space < 1 || !Int64.TryParse(line.Substring(0, space), out size)) return false;
                var file = new FileInfo(Path.Combine(directory, line.Substring(space + 1)));
                if (!file.Exists || file.Length != size) return false;
            }
            return true;
        }

        private static void Unpack(string launcher, Package package, string directory, IProgress<string> progress, Func<bool> cancelled)
        {
            string runtimes = Path.GetDirectoryName(directory);
            System.IO.Directory.CreateDirectory(runtimes);
            string staging = Path.Combine(runtimes, Staging + Guid.NewGuid().ToString("N"));
            try
            {
                using (var file = new FileStream(launcher, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20))
                {
                    CheckHash(file, package, progress, cancelled);
                    using (var part = new FilePart(file, package.Offset, package.Length))
                    using (var zip = new ZipArchive(part, ZipArchiveMode.Read))
                        UnpackFiles(zip, staging, progress, cancelled);
                }
                if (!IsComplete(staging)) throw Damaged();
                if (System.IO.Directory.Exists(directory))
                {
                    if (IsComplete(directory)) return; // Another start was faster.
                    System.IO.Directory.Move(directory, Path.Combine(runtimes, Old + Guid.NewGuid().ToString("N")));
                }
                try { System.IO.Directory.Move(staging, directory); }
                catch (IOException) { if (!IsComplete(directory)) throw; }
            }
            finally { if (System.IO.Directory.Exists(staging)) TryDelete(staging); }
        }

        private static void CheckHash(Stream file, Package package, IProgress<string> progress, Func<bool> cancelled)
        {
            var buffer = new byte[1 << 20];
            using (var hash = SHA256.Create())
            {
                file.Position = package.Offset;
                for (long left = package.Length; left > 0;)
                {
                    if (cancelled()) throw new OperationCanceledException();
                    int read = file.Read(buffer, 0, (int)Math.Min(left, buffer.Length));
                    if (read == 0) throw Damaged();
                    hash.TransformBlock(buffer, 0, read, null, 0);
                    left -= read;
                    Report(progress, "Checking the files", 15 * (package.Length - left) / package.Length);
                }
                hash.TransformFinalBlock(buffer, 0, 0);
                if (!hash.Hash.SequenceEqual(package.Hash)) throw Damaged();
            }
        }

        private static void UnpackFiles(ZipArchive zip, string staging, IProgress<string> progress, Func<bool> cancelled)
        {
            long total = zip.Entries.Sum(entry => entry.Length), done = 0;
            long free = new DriveInfo(Path.GetPathRoot(Path.GetFullPath(staging))).AvailableFreeSpace;
            if (free < total + SpareBytes)
                throw new PortableRuntimeException("Not enough free disk space on " + Path.GetPathRoot(staging) + "\n" +
                    (total + SpareBytes) / (1024 * 1024) + " MB are needed and " + free / (1024 * 1024) + " MB are free.");
            string root = Path.GetFullPath(staging) + Path.DirectorySeparatorChar;
            var buffer = new byte[1 << 18];
            foreach (var entry in zip.Entries)
            {
                string path = Destination(root, entry.FullName);
                System.IO.Directory.CreateDirectory(Path.GetDirectoryName(path));
                using (var input = entry.Open())
                using (var output = new FileStream(path, FileMode.CreateNew, FileAccess.Write))
                    for (int read; (read = input.Read(buffer, 0, buffer.Length)) > 0;)
                    {
                        if (cancelled()) throw new OperationCanceledException();
                        output.Write(buffer, 0, read);
                        done += read;
                        Report(progress, "Unpacking the game files", 15 + 85 * done / Math.Max(1, total));
                    }
            }
        }

        // Only plain relative names, so that nothing is written outside the folder.
        private static string Destination(string root, string name)
        {
            bool plain = name.Length != 0 && name.IndexOfAny(new[] { '\\', ':', '\0' }) < 0 &&
                name.Split('/').All(part => part.Length != 0 && part.Trim(' ', '.').Length != 0);
            string path = plain ? Path.GetFullPath(Path.Combine(root, name.Replace('/', Path.DirectorySeparatorChar))) : "";
            if (!plain || !path.StartsWith(root, StringComparison.OrdinalIgnoreCase))
                throw new PortableRuntimeException("This copy of psxvr_mgs.exe contains an unexpected file name: " + name);
            return path;
        }

        private static void Report(IProgress<string> progress, string phase, long percentage)
        {
            if (progress != null) progress.Report(phase + " (" + percentage + "%)");
        }

        /// <summary>Removes runtimes of other launcher versions that no launcher or game is using.</summary>
        public static void RemoveUnused(string runtimes, string current)
        {
            foreach (string directory in System.IO.Directory.GetDirectories(runtimes))
            {
                string name = Path.GetFileName(directory);
                if (String.Equals(name, current, StringComparison.OrdinalIgnoreCase)) continue;
                // Another launcher may be unpacking right now.
                if (name.StartsWith(Staging) && System.IO.Directory.GetLastWriteTimeUtc(directory) > DateTime.UtcNow.AddDays(-1)) continue;
                bool ours = name.StartsWith(Staging) || name.StartsWith(Old) || File.Exists(Path.Combine(directory, FileList));
                if (!ours || IsInUse(directory)) continue;
                string aside = Path.Combine(runtimes, Old + Guid.NewGuid().ToString("N"));
                try { System.IO.Directory.Move(directory, aside); }
                catch (IOException) { continue; }
                catch (UnauthorizedAccessException) { continue; }
                TryDelete(aside);
            }
        }

        private static bool IsInUse(string directory)
        {
            try
            {
                string mark = Path.Combine(directory, InUse);
                if (File.Exists(mark)) using (new FileStream(mark, FileMode.Open, FileAccess.ReadWrite, FileShare.None)) { }
                foreach (string program in System.IO.Directory.GetFiles(directory, "*.exe", SearchOption.AllDirectories))
                    using (new FileStream(program, FileMode.Open, FileAccess.ReadWrite, FileShare.None)) { }
                return false;
            }
            catch (IOException) { return true; }
            catch (UnauthorizedAccessException) { return true; }
        }

        private static void TryDelete(string directory)
        {
            try { System.IO.Directory.Delete(directory, true); }
            catch (IOException) { } // Tried again at the next start.
            catch (UnauthorizedAccessException) { }
        }

        /// <summary>A read-only window into part of a file, for ZipArchive.</summary>
        private sealed class FilePart : Stream
        {
            private readonly Stream file;
            private readonly long start, length;
            private long position;

            public FilePart(Stream source, long offset, long size) { file = source; start = offset; length = size; }
            public override bool CanRead { get { return true; } }
            public override bool CanSeek { get { return true; } }
            public override bool CanWrite { get { return false; } }
            public override long Length { get { return length; } }
            public override long Position { get { return position; } set { Seek(value, SeekOrigin.Begin); } }

            public override int Read(byte[] buffer, int offset, int count)
            {
                if (position >= length) return 0;
                file.Position = start + position;
                int read = file.Read(buffer, offset, (int)Math.Min(count, length - position));
                position += read;
                return read;
            }

            public override long Seek(long offset, SeekOrigin origin)
            {
                long target = offset + (origin == SeekOrigin.Begin ? 0 : origin == SeekOrigin.End ? length : position);
                if (target < 0) throw new IOException("Seek before the start of the packed files.");
                return position = target;
            }

            public override void Flush() { }
            public override void SetLength(long value) { throw new NotSupportedException(); }
            public override void Write(byte[] buffer, int offset, int count) { throw new NotSupportedException(); }
        }
    }

    /// <summary>The small window of the first start, while the packed files are unpacked.</summary>
    public sealed class UnpackWindow : Form
    {
        private readonly NeonLabel message = new NeonLabel { Text = "Preparing the first start…" };
        private readonly NeonProgress bar = new NeonProgress();
        private volatile bool cancelled;
        private bool finished;
        public Exception Error { get; private set; }

        public UnpackWindow(Action<IProgress<string>, Func<bool>> work)
        {
            Text = "PSX VR: Metal Gear Solid";
            Icon = System.Drawing.Icon.ExtractAssociatedIcon(typeof(UnpackWindow).Assembly.Location);
            AutoScaleMode = AutoScaleMode.None;
            BackColor = Neon.Background;
            Font = Neon.Font(14);
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new System.Drawing.Size(560, 212);
            var hero = new NeonHero();
            hero.SetBounds(0, 0, 560, 134);
            message.SetBounds(24, 144, 512, 24);
            bar.SetBounds(24, 176, 512, 4);
            Controls.Add(hero);
            Controls.Add(message);
            Controls.Add(bar);
            WindowFit.ScaleToSystemDpi(this);
            HandleCreated += delegate { Neon.DarkTitleBar(Handle); };
            Shown += async delegate {
                var progress = new Progress<string>(text => { message.Text = text; bar.Percentage = StartupProgress.Percentage(text); });
                try { await Task.Run(() => work(progress, () => cancelled)); }
                catch (Exception error) { Error = error; }
                finished = true;
                Close();
            };
            FormClosing += (sender, args) => {
                if (finished) return;
                cancelled = true; // Unpack stops, removes what it wrote, and then the window closes.
                message.Text = "Closing…";
                args.Cancel = true;
            };
        }
    }
}

using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using ReIntegral;

/*
 * Checks how the single-file launcher unpacks its runtime: first start, later starts, damaged
 * files, hostile names, old versions and disc preparation. Uses made-up small payloads.
 */
internal static class LauncherPortableTest
{
    private static string work;

    private static void Require(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }

    private static string Folder(string name) { return Path.Combine(work, name); }

    private static byte[] Zip(IDictionary<string, string> files, bool listed = true)
    {
        using (var memory = new MemoryStream())
        {
            using (var zip = new ZipArchive(memory, ZipArchiveMode.Create, true))
            {
                var all = new SortedDictionary<string, string>(files, StringComparer.Ordinal);
                if (listed) all["payload.list"] = String.Concat(files.Select(file => Encoding.UTF8.GetByteCount(file.Value) + " " + file.Key + "\n"));
                foreach (var file in all)
                    using (var output = zip.CreateEntry(file.Key).Open())
                    {
                        var data = Encoding.UTF8.GetBytes(file.Value);
                        output.Write(data, 0, data.Length);
                    }
            }
            return memory.ToArray();
        }
    }

    private static string Launcher(string name, byte[] zip)
    {
        string path = Folder(name);
        var program = Encoding.ASCII.GetBytes("MZ a compiled launcher");
        using (var hash = SHA256.Create())
            File.WriteAllBytes(path, program.Concat(zip).Concat(Encoding.ASCII.GetBytes("PSXVRPK1"))
                .Concat(BitConverter.GetBytes((long)program.Length)).Concat(BitConverter.GetBytes((long)zip.Length)).Concat(hash.ComputeHash(zip)).ToArray());
        return path;
    }

    private static Dictionary<string, string> Files(string version)
    {
        return new Dictionary<string, string> { { "renderer.json", "{}" }, { "game.exe", "program " + version },
            { "godot-project/.generated/shader ção.glsl", new string('x', 300000) }, { "empty.txt", "" } };
    }

    private static string Rejected(string launcher, string root)
    {
        try { PortableRuntime.Open(launcher, root).Dispose(); }
        catch (PortableRuntimeException error) { return error.Message; }
        throw new InvalidOperationException("Accepted: " + Path.GetFileName(launcher));
    }

    private static string[] Runtimes(string root)
    {
        string runtimes = Path.Combine(root, "runtime");
        return Directory.Exists(runtimes) ? Directory.GetDirectories(runtimes) : new string[0];
    }

    private static void Wait(Func<bool> done, string message)
    {
        for (int i = 0; !done(); ++i) { Require(i < 200, message); Thread.Sleep(25); }
    }

    private static void CheckUnpacking()
    {
        string root = Folder("unpack"), launcher = Launcher("one.exe", Zip(Files("1")));
        string directory;
        using (var runtime = PortableRuntime.Open(launcher, root))
        {
            directory = runtime.Directory;
            Require(runtime.Unpacked && directory.StartsWith(Path.Combine(root, "runtime")), "The first start did not unpack");
            foreach (var file in Files("1"))
                Require(File.ReadAllText(Path.Combine(directory, file.Key)) == file.Value, "Wrong content: " + file.Key);
        }
        var stamp = new DateTime(2020, 1, 1, 0, 0, 0, DateTimeKind.Utc);
        File.SetLastWriteTimeUtc(Path.Combine(directory, "game.exe"), stamp);
        using (var runtime = PortableRuntime.Open(launcher, root))
            Require(!runtime.Unpacked && runtime.Directory == directory &&
                File.GetLastWriteTimeUtc(Path.Combine(directory, "game.exe")) == stamp, "The second start unpacked again");
        // Another copy of the same version, somewhere else, uses the same files.
        string moved = Folder("moved.exe");
        File.Copy(launcher, moved);
        using (var runtime = PortableRuntime.Open(moved, root)) Require(!runtime.Unpacked, "A moved launcher unpacked again");

        File.Delete(Path.Combine(directory, "game.exe"));
        using (var runtime = PortableRuntime.Open(launcher, root))
            Require(runtime.Unpacked && File.Exists(Path.Combine(directory, "game.exe")), "A deleted file was not put back");
        File.WriteAllText(Path.Combine(directory, "game.exe"), "short");
        using (var runtime = PortableRuntime.Open(launcher, root))
            Require(runtime.Unpacked && File.ReadAllText(Path.Combine(directory, "game.exe")) == "program 1", "A cut file was not repaired");
        Wait(() => Runtimes(root).Length == 1, "Unpacking left folders behind");
    }

    private static void CheckDamage()
    {
        string root = Folder("damage"), launcher = Launcher("good.exe", Zip(Files("1")));
        var data = File.ReadAllBytes(launcher);
        data[data.Length / 2] ^= 1;
        File.WriteAllBytes(Folder("changed.exe"), data);
        Require(Rejected(Folder("changed.exe"), root).Contains("damaged"), "A changed payload is not reported as damaged");
        Require(Runtimes(root).Length == 0, "A changed payload was unpacked");

        data = File.ReadAllBytes(launcher);
        File.WriteAllBytes(Folder("cut.exe"), data.Take(data.Length - 100).ToArray());
        Require(Rejected(Folder("cut.exe"), root).Contains("incomplete"), "A cut launcher is not reported as incomplete");
        File.WriteAllBytes(Folder("hole.exe"), data.Take(10).Concat(data.Skip(20)).ToArray());
        Require(Rejected(Folder("hole.exe"), root).Contains("damaged"), "A launcher with missing bytes is not reported as damaged");

        Require(Rejected(Launcher("unlisted.exe", Zip(Files("1"), false)), root).Contains("damaged"), "A payload without a list was used");
        Require(Runtimes(root).Length == 0, "A bad payload left files behind");
    }

    private static void CheckNames()
    {
        string root = Folder("names");
        int number = 0;
        foreach (string name in new[] { "../../outside.txt", "..\\..\\outside.txt", "/outside.txt", "C:/outside.txt", "a/../../../outside.txt",
            "a/.. /x", "a//b", "stream:name", "...", " " })
        {
            var files = Files("1");
            files[name] = "escaped";
            string message = Rejected(Launcher("name" + ++number + ".exe", Zip(files)), root);
            Require(message.Contains("unexpected file name"), name + ": " + message);
            Require(Runtimes(root).Length == 0, "Files were left after rejecting " + name);
        }
        Require(Directory.GetFiles(work, "outside.txt", SearchOption.AllDirectories).Length == 0, "A file was written outside the runtime");
    }

    /* Old versions go away, but never one in use, and never anything the launcher did not make. */
    private static void CheckOldVersions()
    {
        string root = Folder("versions"), runtimes = Path.Combine(root, "runtime");
        string foreign = Path.Combine(runtimes, "my files"), outside = Path.Combine(root, "content", "disc");
        Directory.CreateDirectory(foreign);
        Directory.CreateDirectory(outside);
        File.WriteAllText(Path.Combine(foreign, "keep.txt"), "");
        string first = Launcher("v1.exe", Zip(Files("1"))), second = Launcher("v2.exe", Zip(Files("2"))), third = Launcher("v3.exe", Zip(Files("3")));
        string abandoned = Path.Combine(runtimes, ".unpack-old"), working = Path.Combine(runtimes, ".unpack-new");
        Directory.CreateDirectory(abandoned);
        Directory.CreateDirectory(working);
        Directory.SetLastWriteTimeUtc(abandoned, DateTime.UtcNow.AddDays(-3));
        string running;
        using (var one = PortableRuntime.Open(first, root))
        {
            using (var two = PortableRuntime.Open(second, root))
            {
                Wait(() => !Directory.Exists(abandoned), "An abandoned folder was kept");
                PortableRuntime.RemoveUnused(runtimes, Path.GetFileName(two.Directory));
                Require(Directory.Exists(one.Directory), "A version in use was removed");
                Require(Directory.Exists(working), "The folder of a launcher unpacking right now was removed");
                running = two.Directory;
            }
            // No launcher, but a program of that version is still running.
            using (new FileStream(Path.Combine(running, "game.exe"), FileMode.Open, FileAccess.Read, FileShare.Read))
            using (var three = PortableRuntime.Open(third, root))
            {
                PortableRuntime.RemoveUnused(runtimes, Path.GetFileName(three.Directory));
                Require(File.Exists(Path.Combine(running, "game.exe")), "A version with a running program was removed");
            }
        }
        using (var three = PortableRuntime.Open(third, root))
        {
            Wait(() => {
                PortableRuntime.RemoveUnused(runtimes, Path.GetFileName(three.Directory));
                return Runtimes(root).Length == 3; // The current one, "my files" and ".unpack-new".
            }, "Unused versions were kept");
            Require(File.Exists(Path.Combine(foreign, "keep.txt")) && Directory.Exists(outside), "Something else was removed");
        }
    }

    private static void CheckTogether()
    {
        string root = Folder("together"), launcher = Launcher("both.exe", Zip(Files("1")));
        var starts = Enumerable.Range(0, 4).Select(i => Task.Run(() => PortableRuntime.Open(launcher, root))).ToArray();
        Task.WaitAll(starts);
        Require(starts.Select(start => start.Result.Directory).Distinct().Count() == 1, "Two starts at once used different folders");
        foreach (var start in starts) start.Result.Dispose();
        Wait(() => Runtimes(root).Length == 1, "Two starts at once left folders behind");
    }

    private static void CheckDevelopmentBuild()
    {
        string directory = Folder("development");
        Directory.CreateDirectory(directory);
        string launcher = Path.Combine(directory, "psxvr_mgs.exe");
        File.WriteAllText(launcher, "MZ a compiled launcher without a payload, long enough to hold a footer.");
        Require(Rejected(launcher, Folder("unused")).Contains("incomplete"), "A lone launcher without files was accepted");
        File.WriteAllText(Path.Combine(directory, "renderer.json"), "{}");
        using (var runtime = PortableRuntime.Open(launcher, Folder("unused")))
            Require(runtime.Directory == directory && !runtime.Unpacked && !Directory.Exists(Folder("unused")), "A development build must use the files beside it");
    }

    /* The first Play: a stand-in converter reports progress, fails, and is stopped by closing its input. */
    private static void CheckContent()
    {
        string runtime = Folder("content-runtime"), assets = Path.Combine(work, "content", "rev", "godot-content");
        var settings = new Settings { DiscOne = "C:\\my discs\\one.cue", DiscTwo = "C:\\my discs\\two.cue" };
        Require(!PlayerContent.IsReady(assets), "Missing content counts as ready");
        PlayerContent.Prepare(runtime, assets, settings, null, () => false).Wait(); // A development build has no converter.
        string program = PlayerContent.ConverterPath(runtime);
        Directory.CreateDirectory(Path.GetDirectoryName(program));
        File.Copy(Assembly.GetExecutingAssembly().Location, program);
        File.Copy(typeof(PlayerContent).Assembly.Location, Path.Combine(Path.GetDirectoryName(program), "psxvr_mgs.exe"));
        var progress = new Collector();
        PlayerContent.Prepare(runtime, assets, settings, progress, () => false).Wait();
        Require(PlayerContent.IsReady(assets), "Both discs were converted but are not ready");
        Require(progress.Seen.SequenceEqual(new[] { "Preparing your discs, only this once (40%)" }), "Progress: " + String.Join("; ", progress.Seen));
        File.Delete(Path.Combine(assets + "-disc2", "catalog.json"));
        Require(!PlayerContent.IsReady(assets), "Half of the content counts as ready");

        settings.DiscTwo = "fail";
        string message = "";
        try { PlayerContent.Prepare(runtime, assets, settings, progress, () => false).Wait(); }
        catch (AggregateException error) { message = error.InnerException.Message; }
        Require(message == "Your discs could not be prepared.\nDisc 2: wrong disc", "The reason is not shown: " + message);

        settings.DiscTwo = "wait";
        bool cancelled = false;
        try { PlayerContent.Prepare(runtime, assets, settings, progress, () => true).Wait(); }
        catch (AggregateException error) { cancelled = error.InnerException is OperationCanceledException; }
        Require(cancelled, "Closing the launcher does not stop the conversion");
    }

    private sealed class Collector : IProgress<string>
    {
        public readonly List<string> Seen = new List<string>();
        public void Report(string value) { lock (Seen) Seen.Add(value); }
    }

    private static int FakeConverter(string[] args)
    {
        string second = args[Array.IndexOf(args, "--disc-two") + 1], output = args[Array.IndexOf(args, "--output") + 1];
        if (second == "fail") { Console.Error.WriteLine("[disc 2] noise\nDisc 2: wrong disc"); return 1; }
        if (second == "wait") { Console.In.ReadToEnd(); return 1; }
        if (second != "C:\\my discs\\two.cue" || !args.Contains("--stop-with-input") || !args.Contains("--chd-reader")) return 9;
        Console.WriteLine("Something else\nMGS_CONTENT_PROGRESS 40 Disc 1: Converting level 3 of 9");
        foreach (string name in new[] { "godot-content", "godot-content-disc2" })
        {
            Directory.CreateDirectory(Path.Combine(output, name));
            File.WriteAllText(Path.Combine(output, name, "catalog.json"), "{}");
        }
        return 0;
    }

    public static int Main(string[] args)
    {
        if (args.Length != 0) return FakeConverter(args);
        work = Path.Combine(Path.GetTempPath(), "psxvr portable ção " + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(work);
        try
        {
            CheckUnpacking();
            CheckDamage();
            CheckNames();
            CheckOldVersions();
            CheckTogether();
            CheckDevelopmentBuild();
            CheckContent();
        }
        finally { Directory.Delete(work, true); }
        Console.WriteLine("Unpacking, reuse, repair, damage, file names, old versions and disc preparation checks passed.");
        return 0;
    }
}

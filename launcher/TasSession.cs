using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Web.Script.Serialization;
using System.Xml.Serialization;

namespace ReIntegral
{
    /*
     * TAS (input movie) sessions for the launcher. A recording starts at boot and stores, beside
     * tas/<time>.tas, a <time>.tas.session folder with the exact engine arguments, the launcher
     * settings and a copy of the memory cards as they were at the start. A replay boots the same
     * way from copies of those cards in its own folder, so the player's saves are never touched,
     * and the engine replays every pad sample, VR pose and renderer action of the recording.
     */
    public sealed class TasSession
    {
        private static readonly string[] Cards = { "bu00", "bu10" };

        public string MoviePath { get; private set; }
        public string Identity { get; private set; }
        public string WorkingDirectory { get; private set; }
        public bool Replaying { get; private set; }
        /* Engine arguments without the movie options. */
        public string Arguments { get; private set; }
        public Settings Settings { get; private set; }

        public string EngineArguments
        {
            get
            {
                return Arguments + (Replaying ? " --replay-input " : " --record-input ") + GameLaunch.Quote(MoviePath) +
                    " --input-identity " + Identity + " --input-continue 1";
            }
        }

        public static string Folder(string dataDirectory)
        {
            return Path.Combine(dataDirectory, "tas");
        }

        public static TasSession Record(string dataDirectory, Settings settings, string arguments)
        {
            string folder = Folder(dataDirectory);
            Directory.CreateDirectory(folder);
            string name = DateTime.Now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture);
            string movie = Path.Combine(folder, name + ".tas");
            for (int index = 2; File.Exists(movie) || Directory.Exists(movie + ".session"); ++index)
                movie = Path.Combine(folder, name + "-" + index + ".tas");
            string session = movie + ".session";
            Directory.CreateDirectory(session);
            foreach (string card in Cards) CopyTree(Path.Combine(dataDirectory, card), Path.Combine(session, card));
            var xml = new StringWriter(CultureInfo.InvariantCulture);
            new XmlSerializer(typeof(Settings)).Serialize(xml, settings);
            var data = new Dictionary<string, object> {
                { "schema", 1 }, { "created", DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture) },
                { "build", BuildInfo.Version + " (" + BuildInfo.Commit + ")" },
                { "arguments", arguments }, { "settings", xml.ToString() }
            };
            byte[] json = new UTF8Encoding(false).GetBytes(new JavaScriptSerializer().Serialize(data));
            File.WriteAllBytes(Path.Combine(session, "session.json"), json);
            return new TasSession { MoviePath = movie, Identity = Hash(json), WorkingDirectory = dataDirectory,
                Arguments = arguments, Settings = settings };
        }

        public static TasSession Replay(string dataDirectory, string moviePath)
        {
            string movie = Path.GetFullPath(moviePath);
            string session = movie + ".session";
            string json = Path.Combine(session, "session.json");
            if (!File.Exists(movie) || !File.Exists(json))
                throw new FileNotFoundException("A TAS replay needs the .tas file and its .tas.session folder beside it.", movie);
            byte[] bytes = File.ReadAllBytes(json);
            var data = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(Encoding.UTF8.GetString(bytes));
            if (!data.ContainsKey("schema") || Convert.ToInt32(data["schema"], CultureInfo.InvariantCulture) != 1)
                throw new InvalidDataException("Unsupported TAS session: " + json);
            Settings settings;
            using (var reader = new StringReader((string)data["settings"]))
                settings = (Settings)new XmlSerializer(typeof(Settings)).Deserialize(reader);
            string work = Path.Combine(Folder(dataDirectory), "replays",
                Path.GetFileNameWithoutExtension(movie) + "-" + DateTime.Now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture));
            Directory.CreateDirectory(work);
            foreach (string card in Cards) CopyTree(Path.Combine(session, card), Path.Combine(work, card));
            return new TasSession { MoviePath = movie, Identity = Hash(bytes), WorkingDirectory = work, Replaying = true,
                Arguments = (string)data["arguments"], Settings = settings };
        }

        private static string Hash(byte[] bytes)
        {
            using (var sha = SHA256.Create())
            {
                var text = new StringBuilder();
                foreach (byte value in sha.ComputeHash(bytes)) text.Append(value.ToString("x2", CultureInfo.InvariantCulture));
                return text.ToString();
            }
        }

        private static void CopyTree(string source, string destination)
        {
            if (!Directory.Exists(source)) return;
            Directory.CreateDirectory(destination);
            foreach (string file in Directory.GetFiles(source))
                File.Copy(file, Path.Combine(destination, Path.GetFileName(file)), false);
            foreach (string folder in Directory.GetDirectories(source))
                CopyTree(folder, Path.Combine(destination, Path.GetFileName(folder)));
        }
    }
}

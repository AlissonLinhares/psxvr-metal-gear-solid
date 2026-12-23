using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading.Tasks;

namespace ReIntegral
{
    /// <summary>Finds the two game discs among the images in one folder, by content and not by file name.</summary>
    public static class DiscFinder
    {
        // In order of preference: a CUE comes before the BIN it describes.
        private static readonly string[] Extensions = { ".cue", ".chd", ".bin", ".img", ".iso", ".mdf" };
        private const long SmallestImage = 50L * 1024 * 1024;
        private const int MostImages = 40;

        public static List<string> Candidates(string folder)
        {
            return new DirectoryInfo(folder).GetFiles()
                .Select(file => new { file, order = Array.IndexOf(Extensions, file.Extension.ToLowerInvariant()) })
                .Where(entry => entry.order == 0 || entry.order > 0 && entry.file.Length >= SmallestImage)
                .OrderBy(entry => entry.order).ThenBy(entry => entry.file.Name, StringComparer.OrdinalIgnoreCase)
                .Take(MostImages).Select(entry => entry.file.FullName).ToList();
        }

        /// <summary>The paths of Disc 1 and Disc 2; null for one that is not wanted or not there.</summary>
        public static async Task<string[]> Find(string folder, bool[] wanted, Func<string, int, Task<bool>> isDisc)
        {
            var found = new string[2];
            foreach (string path in Candidates(folder))
                for (int disc = 0; disc < 2; ++disc)
                    if (wanted[disc] && found[disc] == null && await isDisc(path, disc + 1))
                    {
                        found[disc] = path;
                        break;
                    }
            return found;
        }
    }
}

using System;
using System.IO;
using System.Security;
using System.Security.Principal;
using Microsoft.Win32;

namespace ReIntegral
{
    /// <summary>
    /// Tells the player early that nothing on this PC can run VR. It looks where Godot's OpenXR loader
    /// looks (the XR_RUNTIME_JSON variable, or ActiveRuntime in the 64-bit HKEY_LOCAL_MACHINE) and only
    /// says so when that loader is certain to fail. Any doubt lets the game start and find out.
    /// </summary>
    public static class VrRuntime
    {
        /// <summary>What runtime.gd prints when OpenXR did not start.</summary>
        internal const string NotReadyLine = "MGS_VR_NOT_READY";
        private const string TryAgain = "Open SteamVR, Meta Quest Link or Virtual Desktop, connect the headset, and press Play again.";
        internal const string NotReady = "The headset is not ready.\n" + TryAgain;
        internal const string Missing = "No VR software was found on this PC.\n" +
            "Install SteamVR, Meta Quest Link or Virtual Desktop, connect the headset, and press Play again.";

        /// <summary>Throws, with a message for the player, if VR cannot start on this PC.</summary>
        public static void Require()
        {
            string problem = Problem(Environment.GetEnvironmentVariable("XR_RUNTIME_JSON"), IsElevated(), ActiveRuntime, FileExists);
            if (problem != null) throw new InvalidOperationException(problem);
        }

        /// <summary>The message for the player, or null when VR may work.</summary>
        internal static string Problem(string variable, bool elevated, Func<string> activeRuntime, Func<string, bool> exists)
        {
            // The loader ignores the variable in a program run as administrator.
            bool overridden = !String.IsNullOrEmpty(variable) && !elevated;
            string path = variable;
            if (!overridden)
            {
                try { path = activeRuntime(); }
                catch (Exception error)
                {
                    if (error is SecurityException || error is UnauthorizedAccessException || error is IOException) return null;
                    throw;
                }
                if (String.IsNullOrEmpty(path)) return Missing;
            }
            // Relative names and names with variables depend on who reads them.
            if (path.IndexOf('%') >= 0 || !IsAbsolute(path) || exists(path)) return null;
            return Missing + "\n" + (overridden ? "XR_RUNTIME_JSON names a file that does not exist: " :
                "Windows names a file that does not exist: ") + path;
        }

        private static bool IsAbsolute(string path)
        {
            return path.StartsWith(@"\\", StringComparison.Ordinal) || path.Length > 2 && path[1] == ':' && (path[2] == '\\' || path[2] == '/');
        }

        private static string ActiveRuntime()
        {
            using (var machine = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry64))
            using (var key = machine.OpenSubKey(@"SOFTWARE\Khronos\OpenXR\1"))
            {
                object value = key == null ? null : key.GetValue("ActiveRuntime", null, RegistryValueOptions.DoNotExpandEnvironmentNames);
                return value == null ? null : value.ToString();
            }
        }

        // This launcher is a 32-bit program: Windows shows it another System32, where the file of
        // Windows Mixed Reality is missing.
        private static bool FileExists(string path)
        {
            if (File.Exists(path)) return true;
            string windows = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
            string system = Path.Combine(windows, "System32") + "\\", name = path.Replace('/', '\\');
            return name.StartsWith(system, StringComparison.OrdinalIgnoreCase) &&
                File.Exists(Path.Combine(windows, "Sysnative", name.Substring(system.Length)));
        }

        private static bool IsElevated()
        {
            using (var user = WindowsIdentity.GetCurrent())
                return new WindowsPrincipal(user).IsInRole(WindowsBuiltInRole.Administrator);
        }
    }
}

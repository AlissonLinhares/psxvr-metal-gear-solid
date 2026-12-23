using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Xml;
using System.Xml.Serialization;

namespace ReIntegral
{
    public sealed class VisualMod
    {
        public string Id = "";
        public string Name = "";
        public string Package = "";
        public bool Enabled = true;

        public override string ToString() { return Name == Id ? Id : Name + " (" + Id + ")"; }
    }

    public sealed class Settings
    {
        public int Version = 1;
        public string RendererId = "";
        public bool GodotLegacyRendering;
        public bool GodotSharpText = true;
        public bool GodotDithering = true;
        public decimal GodotDitherScale = 1.0m;
        public string DiscOne = "";
        public string DiscTwo = "";
        public string Resolution = "1280x720";
        public bool TextureCorrection;
        public bool GeometryPrecision;
        public bool DepthBuffer;
        public string VrMovement = "head";
        public string VrTurn = "smooth";
        public bool VrRoomScale = true;
        // Snake's body in the headset (vr_body.gd); off leaves only the gloves.
        public bool VrBody = true;
        public int VrHeightCm;
        // "Record gameplay": 5-minute MP4s of the VR session (vr_recorder.gd).
        public bool VrRecordVideo;
        // "Record my voice": the microphone in its own WAV beside each video part (mgs-vr-encoder).
        public bool VrRecordVoice;
        // Where the recordings go; empty means GameLaunch.DefaultRecordFolder().
        public string VrRecordFolder = "";
        public bool AllWeapons;
        public string Stage = StageList.Normal;
        // VR tab, "Gameplay": Nostalgic Experience (original gameplay) or Modern VR Experience.
        // The six Modern options are kept while Nostalgic is chosen, but only apply in Modern
        // (GameLaunch.ExperienceEnvironment).
        public string VrExperience = NostalgicExperience;
        public bool ModernHeadshot = true;
        public bool ModernNoDamageCooldown = true;
        public bool ModernEnemyRange = true;
        public bool ModernHearing = true;
        public bool ModernCameraAlert = true;
        public bool ModernCameraAnyFirearm = true;

        public const string NostalgicExperience = "nostalgic", ModernExperience = "modern";

        /// <summary>True only for "modern"; any other saved value plays the original game.</summary>
        [XmlIgnore]
        public bool IsModernExperience { get { return VrExperience == ModernExperience; } }

        // The launcher always plays in VR with physical lenses, and never in widescreen or
        // fullscreen: these are not read from its window. Tools and tests set them directly.
        public bool VrMode;
        public bool VrPhysicalLenses = true;
        public bool Widescreen;
        public bool Fullscreen;

        // Not used any more. Kept so that settings files written by older launchers still load.
        public string TextPack = "", VoicePack = "", MantisMemory = "off", Frames = "0", Advanced = "";
        public bool BonusItems, Invulnerable, AutoCard, FastLoading, CodecTurbo, DebugOverlay;
        public bool VrRecordTas, TasReplayOnMonitor;
        public int VrWorldSize = 100;
        public List<VisualMod> Mods = new List<VisualMod>();

        public static Settings Load(string path)
        {
            if (!File.Exists(path)) return new Settings();
            var options = new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null };
            using (var reader = XmlReader.Create(path, options))
            {
                var settings = (Settings)new XmlSerializer(typeof(Settings)).Deserialize(reader);
                if (settings.Version != 1) throw new InvalidDataException("Unsupported settings version.");
                settings.ValidateDithering();
                return settings;
            }
        }

        public void Save(string path)
        {
            ValidateDithering();
            string temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
            try
            {
                using (var writer = new StreamWriter(temporary, false, new UTF8Encoding(false)))
                    new XmlSerializer(typeof(Settings)).Serialize(writer, this);
                if (File.Exists(path)) File.Replace(temporary, path, null);
                else File.Move(temporary, path);
            }
            finally
            {
                if (File.Exists(temporary)) File.Delete(temporary);
            }
        }

        public void ValidateDithering()
        {
            if (GodotDitherScale < 0.25m || GodotDitherScale > 4.0m)
                throw new ArgumentException("Native dithering pattern scale must be between 0.25 and 4.0.");
        }
    }
}

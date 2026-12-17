using System;

namespace ReIntegral
{
    public sealed partial class Launcher
    {
        // The launcher only runs the VR build, so there is no Graphics tab (user decision, 2026-12-11):
        // the Godot scene renderer is always used, with the values below fixed for every session.
        private const string VrRendererId = "godot";
        private RendererPackage selectedRenderer;
        private RendererPackage activeRenderer;
        private RendererPackage SelectedRenderer { get { return selectedRenderer; } }

        private void LoadRenderers()
        {
            var packages = RendererCatalog.Discover(AppDomain.CurrentDomain.BaseDirectory, dataDirectory);
            selectedRenderer = RendererCatalog.Select(packages, VrRendererId, BuildInfo.DefaultRenderer);
        }

        // Fixed values: always VR with physical lenses, 4:3 in a window (user decision, 2026-12-16);
        // Godot scene rendering, high-quality text, full 8-bit colour with no
        // PS1 dithering (user decision 2026-12-11; Godot draws every primitive in full colour, so the
        // ordered dither must stay off); the native-renderer options (texture correction, subpixel
        // geometry, depth buffer) do not apply to Godot and stay off.
        private static void ApplyFixedValues(Settings settings, RendererPackage renderer)
        {
            settings.RendererId = renderer != null ? renderer.Id : VrRendererId;
            settings.VrMode = true;
            settings.VrPhysicalLenses = true;
            settings.Widescreen = false;
            settings.Fullscreen = false;
            settings.GodotLegacyRendering = false;
            settings.GodotSharpText = true;
            settings.GodotDithering = false;
            settings.GodotDitherScale = 1.0m;
            settings.TextureCorrection = false;
            settings.GeometryPrecision = false;
            settings.DepthBuffer = false;
        }
    }
}

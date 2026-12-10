shader_type spatial;
render_mode unshaded, fog_disabled;

#include "reference_packet.gdshaderinc"
#include "reference_order.gdshaderinc"
varying vec4 affine_shade;
// The snowfield in VR (s12a-s12c; takabe/fog.c turns the original fog off there): a light
// black fog, the same for every camera (eyes and PSG1 scope), so the far field stays visible.
// x where it starts, y where it is fullest (Godot units = 1000 native units), z 1 when on,
// w the most it darkens (0..1). Set by vr_rig.gd.
global uniform vec4 mgs_native_fog;

float native_fog(float depth) {
    if (mgs_native_fog.z < 0.5) return 0.0;
    return smoothstep(mgs_native_fog.x, max(mgs_native_fog.y, mgs_native_fog.x + 0.001), depth) * mgs_native_fog.w;
}

void vertex() {
    POSITION = native_ordered_position(VERTEX, MODELVIEW_MATRIX, PROJECTION_MATRIX);
    vec4 live = live_descriptor(UV2);
    live_uv = live.xy;
    live_page = int(live.z) - 1;
    live_clut = int(live.w);
    vec4 shade = texture(shade_texture, UV2);
    face_visible = shade.a;
    if (face_visible > 0.0) UV = texture(packet_texture, UV2).xy;
    float clip_w = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z;
    affine_shade = vec4(shade.rgb * (255.0 / 128.0), 1.0) * clip_w;
}

void fragment() {
    vec4 texel = reference_texel(UV);
    // A face without packets this frame (face_visible 0) is drawn with its mesh UVs, as in
    // the lit look; discarding it erased heads, chests and arms in cutscenes.
    if (texel.a < 0.5) discard;
    vec3 shade = affine_shade.rgb / affine_shade.a;
    shade *= 1.0 - native_fog(-VERTEX.z);
    vec3 encoded = clamp(texel.rgb * shade, 0.0, 1.0);
    if (quantize_color) {
        vec3 tex5 = floor(texel.rgb * 31.0 + 0.5);
        vec3 col8 = min(floor(shade * 128.0 + 0.5), vec3(255.0));
        encoded = min(tex5 * col8 / 16.0, vec3(255.0)) / 255.0;
    }
    ALBEDO = decode_display_color(encoded);
}

uniform sampler2D albedo_texture : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D shade_texture : filter_nearest, repeat_disable;
uniform sampler2D packet_texture : filter_nearest, repeat_disable;
uniform bool quantize_color = true;
varying flat float face_visible;
uniform sampler2D live_packet_texture : filter_nearest, repeat_disable;
uniform sampler2D live_vram : filter_nearest, repeat_disable;
uniform bool has_live_texture = false;
varying vec2 live_uv;
varying flat int live_page;
varying flat int live_clut;
// Scrolling wall textures (elevator shafts, takabe/tex_scrl.c): the game rotates these
// textures in VRAM; vr_rig.gd sends which (original texture id) and how far. texture_code
// is this material's original texture id (reference_materials.gd), 0 = unknown.
uniform int texture_code = 0;
global uniform ivec4 mgs_tex_scroll_ids0;
global uniform ivec4 mgs_tex_scroll_ids1;
global uniform ivec4 mgs_tex_scroll_rows0;
global uniform ivec4 mgs_tex_scroll_rows1;

// This material's rotation: x rotating rows, y offset; y 0 = not scrolled.
vec2 tex_scroll() {
    if (texture_code == 0) return vec2(0.0);
    int packed = 0;
    for (int i = 0; i < 4; i++) {
        if (mgs_tex_scroll_ids0[i] == texture_code) packed = mgs_tex_scroll_rows0[i];
        if (mgs_tex_scroll_ids1[i] == texture_code) packed = mgs_tex_scroll_rows1[i];
    }
    float rows = float(packed >> 8);
    float offset = float(packed & 255);
    return rows < 1.0 ? vec2(0.0) : vec2(rows, offset);
}

// Row r of the texture shows row (r + offset) mod rows, as VRAM does after the moves; the
// last row (rows = texture height - 1) is not moved by the game and is not moved here.
// Packet UVs are (v + 0.5) / (h + 1) of the texture (mgs_godot_scene.c).
vec2 scrolled_uv(vec2 uv, vec2 scroll) {
    if (scroll.y == 0.0) return uv;
    float y = uv.y * (scroll.x + 1.0);
    if (y < scroll.x) y = mod(y + scroll.y, scroll.x);
    return vec2(uv.x, y / (scroll.x + 1.0));
}

vec4 live_descriptor(vec2 uv) {
    if (!has_live_texture) return vec4(0.0);
    return texture(live_packet_texture, uv);
}

uint live_word(ivec2 point) {
    vec4 pixel = texelFetch(live_vram, point & ivec2(1023, 511), 0);
    uvec4 bits = uvec4(round(pixel * vec4(31.0, 31.0, 31.0, 1.0)));
    return bits.r | (bits.g << 5u) | (bits.b << 10u) | (bits.a << 15u);
}

uint live_color() {
    ivec2 point = ivec2(floor(live_uv)) & ivec2(255);
    int depth = (live_page >> 7) & 3;
    if (depth == 3) return 0u;
    ivec2 base = ivec2((live_page & 15) * 64, ((live_page >> 4) & 1) * 256);
    uint word = live_word(base + ivec2(point.x >> (2 - depth), point.y));
    if (depth == 2) return word;
    int shift = depth == 0 ? (point.x & 3) * 4 : (point.x & 1) * 8;
    uint index = (word >> uint(shift)) & (depth == 0 ? 15u : 255u);
    return live_word(ivec2((live_clut & 63) * 16 + int(index), live_clut >> 6));
}

vec4 reference_texel(vec2 uv) {
    if (!has_live_texture || live_page < 0) {
        vec2 scroll = tex_scroll();
        if (scroll.y == 0.0) return texture(albedo_texture, uv);
        // Mipmap level from the unscrolled UVs: the wrap row would otherwise pick the
        // smallest mipmap and draw a seam line across the wall.
        return textureGrad(albedo_texture, scrolled_uv(uv, scroll), dFdx(uv), dFdy(uv));
    }
    uint color = live_color();
    return vec4(vec3(color & 31u, (color >> 5u) & 31u, (color >> 10u) & 31u) / 31.0, color == 0u ? 0.0 : 1.0);
}

float reference_stp(sampler2D mask, vec2 uv) {
    return has_live_texture && live_page >= 0 ? float((live_color() >> 15u) & 1u) : texture(mask, scrolled_uv(uv, tex_scroll())).r;
}

vec3 decode_display_color(vec3 encoded) {
    return mix(encoded / 12.92, pow((encoded + 0.055) / 1.055, vec3(2.4)),
        greaterThan(encoded, vec3(0.04045)));
}

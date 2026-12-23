#version 440
// One wedge of the app wheel: tinted glass, icon, rim light, sheen, shadow and ambient glow.
// Rebuild after editing: /usr/lib/qt6/bin/qsb --qt6 -o wedge.frag.qsb wedge.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 res;       // item size, including glow padding
    vec2 hub;       // wheel centre, relative to the item centre
    vec2 axis;      // unit vector the wedge points along
    vec2 iconPos;   // icon centre, relative to the item centre
    float iconSize;
    float rIn;
    float rOut;
    float halfAng;
    float open;     // px the straight sides are pushed outwards (launch zoom)
    float gap;
    float twist;    // swirl from spin speed
    float radius;
    float pad;
    float lift;     // 0 = resting, 1 = selected
    float hover;
    float sheen;    // 0..1 sweep across the wedge
    float split;    // chromatic split in px, from spin speed
    float chrome;   // rim + glow strength
    float time;
    float plus;     // 1 = draw a plus instead of an icon
    float light;    // 0 = dark theme, 1 = light theme
    vec4 glass;     // base colour of the wedges
    vec4 ink;       // colour of the plus
};
layout(binding = 1) uniform sampler2D source;

vec4 icon(vec2 p) {
    vec2 uv = p / iconSize + 0.5;
    vec2 inside = step(vec2(0.0), uv) * step(uv, vec2(1.0));
    return texture(source, uv) * inside.x * inside.y;
}

vec3 vivid(vec3 c) {
    float l = dot(c, vec3(0.299, 0.587, 0.114));
    c = max(mix(vec3(l), c, 1.6), 0.0);
    return c / max(max(c.r, max(c.g, c.b)), 0.35);
}

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * res;

    // Wheel space, with the wedge pointing along +x
    vec2 w = p - hub;
    float r = length(w);
    float rm = (rIn + rOut) * 0.5;
    float tw = twist * (r - rm) / max(rm, 1.0);
    vec2 ax = vec2(axis.x * cos(tw) - axis.y * sin(tw), axis.x * sin(tw) + axis.y * cos(tw));
    vec2 q = vec2(dot(w, ax), dot(w, vec2(-ax.y, ax.x)));

    // Rounded annular sector with parallel gaps
    float side = abs(q.y) * cos(halfAng) - q.x * sin(halfAng) + gap * 0.5 - open;
    float ring = abs(r - rm) - (rOut - rIn) * 0.5;
    vec2 e = vec2(side, ring) + radius;
    float sd = length(max(e, 0.0)) + min(max(e.x, e.y), 0.0) - radius;
    float mask = clamp(0.5 - sd / max(fwidth(sd), 1e-4), 0.0, 1.0);

    // Glow colour comes from the icon itself (small mip level = heavy blur)
    vec4 a = vec4(0.0);
    for (int i = 0; i < 4; i++)
        a += textureLod(source, vec2((i & 1) == 0 ? 0.35 : 0.65, i < 2 ? 0.35 : 0.65), 6.0);
    vec3 amb = mix(vivid(a.rgb / max(a.a, 0.05)), mix(vec3(0.85, 0.9, 1.0), vec3(0.5, 0.6, 0.78), light), plus);

    float on = max(lift, hover);

    // Glass: theme coloured, tinted, lighter towards the outside edge
    float up = clamp((r - rIn) / max(rOut - rIn, 1.0), 0.0, 1.0);
    vec3 col = glass.rgb + amb * mix(0.05, 0.13, up) * (1.0 + 0.9 * hover);
    col += amb * mix(0.08, 0.26, up) * lift;
    vec3 pale = mix(glass.rgb, amb, mix(0.05, 0.14, up) + mix(0.06, 0.24, up) * on);
    col = mix(col, pale, light);

    // Icon, split into colour fringes while spinning
    vec2 ip = p - iconPos;
    vec2 ca = vec2(-axis.y, axis.x) * split;
    vec4 mid = icon(ip);
    vec4 ic = vec4(icon(ip + ca).r, mid.g, icon(ip - ca).b, mid.a);
    ic.a = max(ic.a, max(ic.r, max(ic.g, ic.b)));
    float bar = iconSize * 0.27, thick = iconSize * 0.035;
    vec2 ap = abs(ip);
    float pd = min(length(vec2(max(ap.x - bar, 0.0), ap.y)), length(vec2(ap.x, max(ap.y - bar, 0.0)))) - thick;
    ic = mix(ic, vec4(ink.rgb, 1.0) * clamp(0.5 - pd, 0.0, 1.0), plus);
    ic *= mix(vec4(vec3(mix(0.74, 1.0, on)), 1.0), vec4(mix(0.88, 1.0, on)), light);
    col = col * (1.0 - ic.a) + ic.rgb;

    // Sheen sweeps around the wedge
    float along = atan(q.y, q.x) / max(halfAng, 0.01) * 0.5;
    float band = (along - mix(-0.9, 0.9, sheen)) * 5.0;
    col += exp(-band * band) * 0.13 * lift * chrome;

    // Rim: thin edge on every wedge, orbiting highlights on the selected one
    vec2 c = p / max(res * 0.5 - pad, 1.0);
    float orbit = pow(0.5 + 0.5 * cos(2.0 * atan(c.y, c.x) - time * 1.6), 5.0);
    float edge = smoothstep(2.6, 0.6, abs(sd + 1.4)) * chrome;
    vec3 rim = mix(mix(vec3(1.0), amb, 0.35) * mix(0.35, 1.0, orbit), amb * mix(0.85, 0.6, orbit), light);
    col = mix(col, rim, edge * mix(0.14 + 0.45 * hover, 0.55 + 0.45 * orbit, lift));
    col += amb * exp(min(sd, 0.0) / 16.0) * 0.2 * on * chrome * (1.0 - light);

    // Outside: shadow plus glow, both reaching zero before the item edge
    float out_ = max(sd, 0.0);
    float fall = 1.0 - smoothstep(pad * 0.3, pad * 0.95, out_);
    float breathe = 0.9 + 0.1 * sin(time * 2.0);
    float glow = exp(-out_ / (pad * 0.3)) * (0.6 * lift + 0.18 * hover * (1.0 - lift)) * breathe * fall * chrome;
    float shadow = exp(-out_ / 14.0) * mix(0.4, 0.22, light) * fall * chrome;
    vec4 outside = vec4(amb * glow, max(shadow, glow * 0.7));

    fragColor = mix(outside, vec4(col, 1.0), mask) * qt_Opacity;
}

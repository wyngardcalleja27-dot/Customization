#version 440
// One slanted card: image, colour grade, rim light, sheen, shadow and ambient glow.
// Rebuild after editing: /usr/lib/qt6/bin/qsb --qt6 -o card.frag.qsb card.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 res;      // item size, including glow padding
    vec2 card;     // card size
    vec2 img;      // size the image is drawn at (covers the card)
    float pan;     // parallax offset in px
    float skew;    // horizontal px per vertical px
    float radius;
    float pad;
    float lift;   // 0 = side strip, 1 = active
    float hover;
    float sheen;   // 0..1 sweep across the card
    float split;   // chromatic split in px, from scroll speed
    float chrome;  // rim + glow strength
    float time;
};
layout(binding = 1) uniform sampler2D source;

// Inigo Quilez, exact parallelogram distance
float sdPara(vec2 p, float wi, float he, float sk) {
    vec2 e = vec2(sk, he);
    p = p.y < 0.0 ? -p : p;
    vec2 w = p - e;
    w.x -= clamp(w.x, -wi, wi);
    vec2 d = vec2(dot(w, w), -w.y);
    float s = p.x * e.y - p.y * e.x;
    p = s < 0.0 ? -p : p;
    vec2 v = p - vec2(wi, 0.0);
    v -= e * clamp(dot(v, e) / dot(e, e), -1.0, 1.0);
    d = min(d, vec2(dot(v, v), wi * he - abs(s)));
    return sqrt(d.x) * sign(-d.y);
}

vec3 vivid(vec3 c) {
    float l = dot(c, vec3(0.299, 0.587, 0.114));
    c = max(mix(vec3(l), c, 1.7), 0.0);
    return c / max(max(c.r, max(c.g, c.b)), 0.35);
}

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * res;
    float he = card.y * 0.5 - radius;
    float sd = sdPara(p, card.x * 0.5 - radius, he, -skew * he) - radius;
    float mask = clamp(0.5 - sd / max(fwidth(sd), 1e-4), 0.0, 1.0);

    vec2 uv = 0.5 + (p - vec2(pan, 0.0)) / img;
    vec2 ca = vec2(split / img.x, 0.0);
    vec3 col = vec3(texture(source, uv + ca).r,
                    texture(source, uv).g,
                    texture(source, uv - ca).b);

    // Grade: side strips are dimmer and slightly desaturated
    float lum = dot(col, vec3(0.299, 0.587, 0.114));
    vec3 dimmed = mix(vec3(lum), col, 0.65 + 0.35 * hover) * (0.64 + 0.26 * hover);
    dimmed *= 1.0 - 0.35 * smoothstep(-0.1, 0.5, p.y / card.y);
    col = mix(dimmed, col, lift);

    // Glow colour comes from the picture itself (small mip level = heavy blur)
    vec2 guv = clamp(uv, 0.12, 0.88);
    vec3 amb = vec3(0.0);
    for (int i = 0; i < 4; i++) {
        vec2 o = vec2((i & 1) == 0 ? -1.0 : 1.0, i < 2 ? -1.0 : 1.0) * 0.07;
        amb += textureLod(source, guv + o, 6.0).rgb;
    }
    amb = vivid(amb * 0.25);

    // Diagonal sheen
    float along = (p.x + p.y * skew) / card.x;
    float band = (along - mix(-0.9, 0.9, sheen)) * 6.0;
    col += exp(-band * band) * 0.15 * lift;

    // Rim: thin edge on every card, orbiting highlights on the active one
    float ang = atan(p.y / card.y, p.x / card.x);
    float orbit = pow(0.5 + 0.5 * cos(2.0 * ang - time * 1.6), 5.0);
    float edge = smoothstep(2.6, 0.6, abs(sd + 1.4)) * chrome;
    vec3 rim = mix(vec3(1.0), amb, 0.35) * mix(0.35, 1.0, orbit);
    col = mix(col, rim, edge * mix(0.14 + 0.35 * hover, 0.55 + 0.45 * orbit, lift));
    col += amb * exp(sd / 16.0) * 0.22 * lift * chrome;

    // Outside: shadow plus glow, both reaching zero before the item edge
    float out_ = max(sd, 0.0);
    float fall = 1.0 - smoothstep(pad * 0.3, pad, out_);
    float breathe = 0.9 + 0.1 * sin(time * 2.0);
    float glow = exp(-out_ / (pad * 0.3)) * 0.6 * lift * breathe * fall * chrome;
    float shadow = exp(-out_ / 14.0) * 0.45 * fall * chrome;
    vec4 outside = vec4(amb * glow, max(shadow, glow * 0.7));

    fragColor = mix(outside, vec4(col, 1.0), mask) * qt_Opacity;
}

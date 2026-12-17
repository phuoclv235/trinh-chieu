#include <metal_stdlib>
using namespace metal;

// Tham số chung cho một hình chữ nhật có texture.
// Bố cục phải khớp `QuadParams` trong Compositor.swift (48 byte).
struct QuadParams {
    float4 rect;     // x, y, rộng, cao theo điểm ảnh của khung đích, gốc ở góc trên trái
    float4 uvRect;   // u0, v0, rộng, cao trong texture (dùng để cắt khi `fill`)
    float2 target;   // kích thước khung đích theo điểm ảnh
    float opacity;   // độ mờ của cả hình
    float mixT;      // hệ số hoà tan giữa texture 0 và texture 1
};

struct QuadOut {
    float4 position [[position]];
    float2 uv;
};

// Bốn đỉnh theo thứ tự triangle strip: (0,0) (1,0) (0,1) (1,1).
vertex QuadOut quad_vertex(uint vid [[vertex_id]], constant QuadParams &p [[buffer(0)]]) {
    float2 corner = float2(float(vid & 1u), float(vid >> 1u));
    float2 pixel = p.rect.xy + corner * p.rect.zw;
    float2 ndc = float2(pixel.x / p.target.x * 2.0 - 1.0, 1.0 - pixel.y / p.target.y * 2.0);
    QuadOut out;
    out.position = float4(ndc, 0.0, 1.0);
    out.uv = p.uvRect.xy + corner * p.uvRect.zw;
    return out;
}

// Màu đã nhân sẵn alpha (premultiplied); trộn trong không gian gamma sRGB.
fragment float4 quad_fragment(QuadOut in [[stage_in]],
                              constant QuadParams &p [[buffer(0)]],
                              texture2d<float> tex [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    return tex.sample(s, in.uv) * p.opacity;
}

// Hoà tan: trộn texture 0 (cảnh cũ) và texture 1 (cảnh mới) theo `mixT`.
fragment float4 dissolve_fragment(QuadOut in [[stage_in]],
                                  constant QuadParams &p [[buffer(0)]],
                                  texture2d<float> from [[texture(0)]],
                                  texture2d<float> to [[texture(1)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float4 a = from.sample(s, in.uv);
    float4 b = to.sample(s, in.uv);
    return mix(a, b, clamp(p.mixT, 0.0, 1.0)) * p.opacity;
}

// Mặt nạ bo góc và chỉnh màu của một lớp (TB.3). Bố cục phải khớp `MaskParams` trong Compositor.swift (48 byte).
struct MaskParams {
    float4 rect;     // vùng của lớp theo điểm ảnh của khung đích
    float radius;    // bán kính bo góc, điểm ảnh
    float opacity;   // độ mờ của cả lớp
    float2 pad;
    float4 adjust;   // độ sáng (-1...1), tương phản, bão hoà, 1 khi có chỉnh màu
};

// Chỉnh màu trên màu đã nhân sẵn alpha: độ sáng âm làm tối theo tỉ lệ (giữ chi tiết vùng tối), dương kéo về trắng;
// tương phản quanh 0,5; bão hoà trộn với độ chói Rec. 709.
static float4 adjust_color(float4 c, float4 adjust) {
    if (adjust.w < 0.5 || c.a <= 0.0) {
        return c;
    }
    float3 rgb = c.rgb / c.a;
    float b = adjust.x;
    rgb = b < 0.0 ? rgb * (1.0 + b) : rgb + (1.0 - rgb) * b;
    rgb = (rgb - 0.5) * adjust.y + 0.5;
    float luma = dot(rgb, float3(0.2126, 0.7152, 0.0722));
    rgb = mix(float3(luma), rgb, adjust.z);
    return float4(clamp(rgb, 0.0, 1.0) * c.a, c.a);
}

// Hình chữ nhật bo góc cho viền và bóng. Bố cục phải khớp `ShapeParams` trong Compositor.swift (48 byte).
struct ShapeParams {
    float4 rect;     // hình theo điểm ảnh của khung đích
    float4 color;    // màu đã nhân sẵn alpha
    float radius;    // bán kính bo góc
    float stroke;    // > 0: chỉ vẽ viền dày chừng này, nằm trong mép
    float softness;  // > 0: mép nhoè chừng này (bóng)
    float pad;
};

// Khoảng cách có dấu từ điểm `p` tới mép hình chữ nhật bo góc (âm là bên trong).
static float rounded_box_distance(float2 p, float4 rect, float radius) {
    float2 half_size = rect.zw * 0.5;
    float r = clamp(radius, 0.0, min(half_size.x, half_size.y));
    float2 q = abs(p - (rect.xy + half_size)) - half_size + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// Như `quad_fragment` nhưng cắt theo hình bo góc của lớp, mép khử răng cưa một điểm ảnh, và chỉnh màu nếu có.
fragment float4 masked_fragment(QuadOut in [[stage_in]],
                                constant QuadParams &p [[buffer(0)]],
                                constant MaskParams &m [[buffer(1)]],
                                texture2d<float> tex [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float d = rounded_box_distance(in.position.xy, m.rect, m.radius);
    float cover = clamp(0.5 - d, 0.0, 1.0);
    return adjust_color(tex.sample(s, in.uv), m.adjust) * (p.opacity * m.opacity * cover);
}

// Tách nền người (TV.5). Bố cục phải khớp `MatteParams` trong Compositor.swift (16 byte).
struct MatteParams {
    float strength;  // 0: nguyên khung, 1: tách hẳn (mờ dần 0,3 giây khi đổi)
    float lo;        // giá trị mặt nạ dưới ngưỡng này là phông
    float hi;        // trên ngưỡng này là người; giữa hai ngưỡng là viền mềm
    float pad;
};

// Như `masked_fragment` nhưng nhân thêm mặt nạ người (texture 1, một kênh, cùng toạ độ uv với khung camera, lọc song
// tuyến khi phóng). Màu đã nhân sẵn alpha nên chỉ cần nhân cả bốn kênh.
fragment float4 matte_fragment(QuadOut in [[stage_in]],
                               constant QuadParams &p [[buffer(0)]],
                               constant MaskParams &m [[buffer(1)]],
                               constant MatteParams &t [[buffer(2)]],
                               texture2d<float> tex [[texture(0)]],
                               texture2d<float> matte [[texture(1)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float d = rounded_box_distance(in.position.xy, m.rect, m.radius);
    float cover = clamp(0.5 - d, 0.0, 1.0);
    float person = smoothstep(t.lo, t.hi, matte.sample(s, in.uv).r);
    float keep = mix(1.0, person, clamp(t.strength, 0.0, 1.0));
    return adjust_color(tex.sample(s, in.uv), m.adjust) * (p.opacity * m.opacity * cover * keep);
}

// Viền hoặc bóng mềm của một lớp, không cần texture.
fragment float4 shape_fragment(QuadOut in [[stage_in]], constant ShapeParams &s [[buffer(1)]]) {
    float d = rounded_box_distance(in.position.xy, s.rect, s.radius);
    float alpha;
    if (s.stroke > 0.0) {
        alpha = clamp(0.5 - d, 0.0, 1.0) * clamp(0.5 + d + s.stroke, 0.0, 1.0);
    } else if (s.softness > 0.0) {
        alpha = 1.0 - smoothstep(-s.softness, s.softness, d);
    } else {
        alpha = clamp(0.5 - d, 0.0, 1.0);
    }
    return s.color * alpha;
}

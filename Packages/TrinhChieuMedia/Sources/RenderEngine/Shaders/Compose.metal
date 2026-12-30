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
    float lift;      // 1: khung video HLG, nâng tông (`hlg_lift`)
    float pad;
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

// Video HLG (dò lỗi 25/12, M10): AVFoundation chuyển tông về Rec.709 nhưng đặt trắng tham chiếu HLG ở khoảng 60%
// (154/255), nên LED tối. Nâng ánh sáng tuyến tính (BT.1886, mũ 2,4) lên `gain` lần, giữ nguyên dưới điểm gối `knee`,
// nén mềm phía trên để các mức sáng hơn trắng tham chiếu vẫn tách nhau và đỉnh 100% vẫn là 255. Liền và trơn tại gối.
// Bản Swift để test đối chiếu: `HLGLift.apply` trong Compositor.swift; hằng số phải khớp.
static float4 hlg_lift(float4 c, float lift) {
    if (lift < 0.5 || c.a <= 0.0) {
        return c;
    }
    const float gain = 2.2;
    const float knee = 0.5;
    const float a = (gain - 1.0) / (1.0 - knee);
    float3 x = pow(max(c.rgb / c.a, 0.0), 2.4) * gain;
    float3 t = max(x - knee, 0.0) / (gain - knee);
    float3 rolled = knee + (1.0 - knee) * t * (a + 1.0) / (t * a + 1.0);
    float3 y = select(x, rolled, x > knee);
    return float4(pow(clamp(y, 0.0, 1.0), 1.0 / 2.4) * c.a, c.a);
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
    return adjust_color(hlg_lift(tex.sample(s, in.uv), m.lift), m.adjust) * (p.opacity * m.opacity * cover);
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

// Chỉnh hình nguồn vào (N3a.2). Bố cục phải khớp `SourceParams` trong Compositor.swift (48 byte): ba hàng của ma
// trận màu 3x4 (cột cuối là phần cộng). Xoay 180 độ đã đảo toạ độ uv ở phía CPU.
struct SourceParams {
    float4 r0;
    float4 r1;
    float4 r2;
};

// Ma trận màu trên màu đã nhân sẵn alpha: bỏ nhân alpha, nhân ma trận, kẹp, nhân lại.
static float4 source_color(float4 c, constant SourceParams &sp) {
    if (c.a <= 0.0) {
        return c;
    }
    float4 rgb1 = float4(c.rgb / c.a, 1.0);
    float3 rgb = float3(dot(sp.r0, rgb1), dot(sp.r1, rgb1), dot(sp.r2, rgb1));
    return float4(clamp(rgb, 0.0, 1.0) * c.a, c.a);
}

// Như `masked_fragment`, thêm chỉnh hình nguồn trước chỉnh màu của lớp.
fragment float4 source_fragment(QuadOut in [[stage_in]],
                                constant QuadParams &p [[buffer(0)]],
                                constant MaskParams &m [[buffer(1)]],
                                constant SourceParams &sp [[buffer(3)]],
                                texture2d<float> tex [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float d = rounded_box_distance(in.position.xy, m.rect, m.radius);
    float cover = clamp(0.5 - d, 0.0, 1.0);
    float4 c = source_color(tex.sample(s, in.uv), sp);
    return adjust_color(c, m.adjust) * (p.opacity * m.opacity * cover);
}

// Như `matte_fragment`, thêm chỉnh hình nguồn. Mặt nạ dùng chung toạ độ uv với khung (kể cả khi xoay 180 độ).
fragment float4 source_matte_fragment(QuadOut in [[stage_in]],
                                      constant QuadParams &p [[buffer(0)]],
                                      constant MaskParams &m [[buffer(1)]],
                                      constant MatteParams &t [[buffer(2)]],
                                      constant SourceParams &sp [[buffer(3)]],
                                      texture2d<float> tex [[texture(0)]],
                                      texture2d<float> matte [[texture(1)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float d = rounded_box_distance(in.position.xy, m.rect, m.radius);
    float cover = clamp(0.5 - d, 0.0, 1.0);
    float person = smoothstep(t.lo, t.hi, matte.sample(s, in.uv).r);
    float keep = mix(1.0, person, clamp(t.strength, 0.0, 1.0));
    float4 c = source_color(tex.sample(s, in.uv), sp);
    return adjust_color(c, m.adjust) * (p.opacity * m.opacity * cover * keep);
}

// Khoá màu (TV.7). Bố cục phải khớp `ChromaParams` trong Compositor.swift (32 byte). Phép tính khớp
// `ChromaKey.apply` của lõi (test bảng màu chạy trên Linux).
struct ChromaParams {
    float keyCb;     // Cb, Cr của màu phông theo BT.709
    float keyCr;
    float lower;     // khoảng cách Cb, Cr dưới mức này là phông
    float upper;     // trên mức này giữ nguyên; giữa hai mức là viền mềm
    float spill;     // khử ám màu phông, 0...1
    int dominant;    // kênh trội của màu phông: 0 đỏ, 1 lục, 2 lam
    float2 pad;
};

// Như `source_fragment`, thêm khoá màu tính từ màu gốc của khung (trước chỉnh hình, để chỉnh sáng không làm lệch khoá).
// Khử ám: kéo kênh trội về trung bình hai kênh còn lại. Màu đã nhân sẵn alpha nên nhân cả bốn kênh với độ giữ lại.
fragment float4 source_chroma_fragment(QuadOut in [[stage_in]],
                                       constant QuadParams &p [[buffer(0)]],
                                       constant MaskParams &m [[buffer(1)]],
                                       constant SourceParams &sp [[buffer(3)]],
                                       constant ChromaParams &k [[buffer(4)]],
                                       texture2d<float> tex [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float d = rounded_box_distance(in.position.xy, m.rect, m.radius);
    float cover = clamp(0.5 - d, 0.0, 1.0);
    float4 raw = tex.sample(s, in.uv);
    float3 rgb = raw.a > 0.0 ? clamp(raw.rgb / raw.a, 0.0, 1.0) : float3(0.0);
    float luma = dot(rgb, float3(0.2126, 0.7152, 0.0722));
    float2 chroma = float2((rgb.b - luma) / 1.8556, (rgb.r - luma) / 1.5748);
    float keep = smoothstep(k.lower, max(k.upper, k.lower + 0.001), distance(chroma, float2(k.keyCb, k.keyCr)));
    int dom = clamp(k.dominant, 0, 2);
    float others = (rgb[(dom + 1) % 3] + rgb[(dom + 2) % 3]) * 0.5;
    if (rgb[dom] > others) {
        rgb[dom] -= (rgb[dom] - others) * clamp(k.spill, 0.0, 1.0);
    }
    float4 c = source_color(float4(rgb * raw.a, raw.a), sp);
    return adjust_color(c, m.adjust) * (p.opacity * m.opacity * cover * keep);
}

// Kéo góc và mặt nạ đầu ra (N8.2). Bố cục phải khớp `WarpParams` trong Compositor.swift (208 byte). Quad phủ cả màn,
// uv 0...1 theo màn; `h0..h2` là ba hàng của ma trận nghịch (màn → khung), toạ độ tỉ lệ, gốc trên trái.
struct WarpParams {
    float4 h0;
    float4 h1;
    float4 h2;
    float4 edges;    // che mép trên, phải, dưới, trái (tỉ lệ khung)
    float feather;   // mép mềm (tỉ lệ khung)
    int blockCount;  // số ô che dùng trong `blocks`
    float2 pad;
    float4 blocks[8]; // ô che: x, y, rộng, cao (tỉ lệ khung)
};

// Độ phủ mặt nạ tại điểm `p` của khung: 1 là hiện, 0 là che.
static float warp_mask(float2 p, constant WarpParams &w) {
    float f = max(w.feather, 1e-5);
    float keep = smoothstep(w.edges.w, w.edges.w + f, p.x)
        * smoothstep(w.edges.x, w.edges.x + f, p.y)
        * smoothstep(w.edges.y, w.edges.y + f, 1.0 - p.x)
        * smoothstep(w.edges.z, w.edges.z + f, 1.0 - p.y);
    int count = clamp(w.blockCount, 0, 8);
    for (int i = 0; i < count; i++) {
        float4 b = w.blocks[i];
        float2 lo = b.xy;
        float2 hi = b.xy + b.zw;
        float inside = smoothstep(lo.x - f, lo.x, p.x) * smoothstep(lo.y - f, lo.y, p.y)
            * (1.0 - smoothstep(hi.x, hi.x + f, p.x)) * (1.0 - smoothstep(hi.y, hi.y + f, p.y));
        // Mép phải, mép dưới viết dạng 1 - smoothstep(thấp, cao): Metal không xác định smoothstep có mép ngược
        // (dò lỗi 25/12, M22).
        keep *= 1.0 - inside;
    }
    return keep;
}

// Từ điểm trên màn tìm điểm của khung (chiếu phẳng, đúng phối cảnh), lấy mẫu, nhân mặt nạ. Ngoài tứ giác là đen.
fragment float4 warp_fragment(QuadOut in [[stage_in]],
                              constant WarpParams &w [[buffer(1)]],
                              texture2d<float> tex [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float3 q = float3(in.uv, 1.0);
    float3 m = float3(dot(w.h0.xyz, q), dot(w.h1.xyz, q), dot(w.h2.xyz, q));
    if (m.z <= 1e-6) {
        return float4(0.0, 0.0, 0.0, 1.0);
    }
    float2 p = m.xy / m.z;
    if (p.x < 0.0 || p.y < 0.0 || p.x > 1.0 || p.y > 1.0) {
        return float4(0.0, 0.0, 0.0, 1.0);
    }
    float4 c = tex.sample(s, p);
    return float4(c.rgb * warp_mask(p, w), 1.0);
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

// Nền chuyển động (N7.2). Bố cục phải khớp `GeneratedParams` trong GeneratedBackgroundPool.swift (96 byte).
// Mọi chuyển động dùng hàm tuần hoàn theo `phase` = 2π · t / 120 với hệ số nguyên, nên t lấy dư 120 giây không có mối
// nối. Màu ra đã nhân alpha (alpha luôn 1).
struct GeneratedParams {
    float4 c0;      // màu nền chính
    float4 c1;
    float4 c2;
    float4 c3;
    float phase;    // 0 ..< 2π
    float depth;    // 0...1
    float dim;      // 0...0,8
    float grain;    // 0...1
    int style;      // 0 drift, 1 glow, 2 silk, 3 dust
    uint seed;
    float2 size;    // cỡ texture, điểm ảnh
};

static float gen_hash(float2 p, uint seed) {
    float3 q = fract(float3(p.xyx) * 0.1031 + float(seed % 9973u) * 0.000173);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

// Một quầng mềm quanh `center`, bán kính `r` theo tỉ lệ khung.
static float gen_blob(float2 uv, float2 center, float r) {
    float2 d = uv - center;
    return exp(-dot(d, d) / (r * r));
}

fragment float4 generated_fragment(QuadOut in [[stage_in]],
                                   constant GeneratedParams &g [[buffer(1)]]) {
    float2 uv = in.uv;
    float aspect = g.size.x / max(g.size.y, 1.0);
    float2 p = float2(uv.x * aspect, uv.y);
    float ph = g.phase;
    float s = float(g.seed % 1000u) * 0.00628;
    float3 base = g.c0.rgb;
    float3 col = base;
    float k = mix(0.35, 1.0, g.depth);

    if (g.style == 1) {
        // Vầng sáng: ba quầng lớn dần rồi tan, lệch pha nhau.
        for (int i = 0; i < 3; i++) {
            float fi = float(i);
            float life = 0.5 + 0.5 * sin(ph * (1.0 + fi) + s + fi * 2.1);
            float2 c = float2(aspect * (0.25 + 0.25 * fi + 0.06 * sin(ph + fi)), 0.35 + 0.2 * cos(ph * 2.0 + fi * 1.7));
            float3 tint = i == 1 ? g.c2.rgb : g.c1.rgb;
            col = mix(col, tint, k * life * gen_blob(p, c, 0.25 + 0.2 * life));
        }
    } else if (g.style == 2) {
        // Vân lụa: dải sóng mềm chạy ngang.
        float w = 0.0;
        for (int i = 0; i < 4; i++) {
            float fi = float(i);
            float y = 0.3 + 0.13 * fi + 0.07 * sin(p.x * (2.0 + fi) + ph * (1.0 + fi) + s);
            w += exp(-pow((uv.y - y) / (0.05 + 0.015 * fi), 2.0)) * (0.55 - 0.08 * fi);
        }
        col = mix(base, g.c1.rgb, k * gen_blob(p, float2(aspect * 0.5, 0.5), 0.9));
        col = mix(col, g.c2.rgb, clamp(w * k, 0.0, 1.0));
    } else {
        // Chuyển màu chậm (cả nền của Bụi sáng): hai mảng màu lớn trôi.
        float2 a = float2(aspect * (0.3 + 0.12 * sin(ph + s)), 0.35 + 0.1 * cos(ph * 2.0 + s));
        float2 b = float2(aspect * (0.75 + 0.1 * cos(ph + s * 1.3)), 0.7 + 0.1 * sin(ph * 3.0));
        col = mix(col, g.c1.rgb, k * gen_blob(p, a, 0.75));
        col = mix(col, g.c2.rgb, k * 0.85 * gen_blob(p, b, 0.6));
        col = mix(col, g.c3.rgb, k * 0.35 * gen_blob(p, float2(aspect * 0.5, 1.1), 0.5));
        if (g.style == 3) {
            // Bụi sáng: hạt nhỏ trôi lên chậm (một vòng trọn mỗi chu kỳ), lấp lánh nhẹ.
            float2 cell = p * 22.0 + float2(0.0, ph / 6.2831853 * 22.0);
            float2 id = floor(cell);
            id.y -= 22.0 * floor(id.y / 22.0);   // tuần hoàn theo chu kỳ trôi, để hết chu kỳ không đổi hạt
            float2 f = fract(cell) - 0.5;
            float h = gen_hash(id, g.seed);
            float2 off = float2(gen_hash(id + 7.0, g.seed), gen_hash(id + 13.0, g.seed)) - 0.5;
            float d = length(f - off * 0.6);
            float twinkle = 0.6 + 0.4 * sin(ph * 4.0 + h * 6.2831853);
            float dot_ = (1.0 - smoothstep(0.0, 0.09, d)) * step(0.72, h) * twinkle;
            col += float3(1.0, 0.95, 0.86) * dot_ * 0.55;
        }
    }

    col *= (1.0 - g.dim);
    // Hạt mịn chống sọc màu trên LED: nhiễu ±1,5/255 theo điểm ảnh, đổi theo pha.
    float n = gen_hash(in.position.xy + floor(ph * 30.0), g.seed) - 0.5;
    col += n * g.grain * (3.0 / 255.0);
    return float4(clamp(col, 0.0, 1.0), 1.0);
}

// 宝箱・セーブビーコン・レバー・拾う物（ItemView、部品 godot/assets/kit/props/）の材質。1 つの物を 1 回で描くため、材質は部品に 1 つだけ：
// 頂点の色の RGB = 色（線形）、A = 光り方の番号（1 つや消し、0.8 黒鉛、0.6 真鍮、0.4 ガラス、0 発光。tools/blender/kit/props_items.py の LOOK）。
// 部屋のキットの材質は使わない（遺構と町のどちらの部屋でも同じ色に見える）。
// UV はメートル（部品の座標）。汚れの型（kit/grime/masks.png の G・A）は部品に付いて動く（回る・浮く物でも模様が流れない）。
shader_type spatial;

uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable, hint_default_black;
// 発光の強さ（物ごと：待機・起動、閉・開で ItemView が変える）
uniform float glow = 1.6;
// 自分の明るさ：灯の無い所でも形が読めるように、色の何割かを発光に足す（拾う物だけ）
uniform float self_lit = 0.0;
// 汚れの強さ（0 = 新品）
uniform float worn = 1.0;

// 線形 → sRGB。gl_compatibility（スマホ・ブラウザ版）では、ALBEDO・EMISSION は sRGB で渡す決まり（描画の側が線形へ直す）。
// 頂点の色は線形なので、そのまま渡すと 2 回線形へ直され、真鍮も琥珀も赤黒くなる
vec3 to_out(vec3 c, bool srgb) {
	vec3 s = mix(1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055, 12.92 * c, step(c, vec3(0.0031308)));
	return srgb ? s : c;
}

void fragment() {
	float k = COLOR.a;
	vec3 c = COLOR.rgb;
	float matte = step(0.9, k);
	float lit = 1.0 - step(0.2, k);
	float glass = step(0.3, k) * (1.0 - step(0.5, k));
	float brass = step(0.5, k) * (1.0 - step(0.7, k));
	// 汚れの斑（茶を掛ける）と欠け（錆の点）。つや消しの面に強く、金具に弱く。光る所・ガラスには付けない
	vec4 m = texture(detail_tex, UV / 1.3 + vec2(0.21, 0.43));
	float g = smoothstep(0.52, 0.80, m.g) * (0.5 * matte + 0.35 * (1.0 - matte)) * worn;
	float ch = smoothstep(0.93, 0.97, texture(detail_tex, UV / 0.5 + vec2(0.63, 0.17)).a) * matte * 0.6 * worn;
	float clean = (1.0 - lit) * (1.0 - glass);
	c = mix(c, c * vec3(0.62, 0.44, 0.30), g * clean);
	c = mix(c, vec3(0.20, 0.115, 0.06), ch * clean);
	// 光る面：部屋の明かりを受けると白く飛ぶので、受ける分は 3 割にし、発光は色を少し濃くする（琥珀のまま明るい）
	vec3 e = c * mix(vec3(1.0), c, 0.6);
	ALBEDO = to_out(c * mix(1.0, 0.3, lit), OUTPUT_IS_SRGB);
	ROUGHNESS = mix(mix(0.74, 0.5, 1.0 - matte), 0.12, glass);
	METALLIC = brass * 0.35 + (1.0 - matte) * (1.0 - brass) * (1.0 - lit) * (1.0 - glass) * 0.1;
	EMISSION = to_out(e * lit * glow + c * (1.0 - lit) * self_lit, OUTPUT_IS_SRGB);
}

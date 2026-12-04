shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 wall_color : source_color = vec4(0.09, 0.10, 0.12, 1.0);
uniform vec4 dark_glass_color : source_color = vec4(0.03, 0.04, 0.06, 1.0);
uniform vec4 lit_warm_color : source_color = vec4(1.0, 0.84, 0.50, 1.0);
uniform vec4 lit_cool_color : source_color = vec4(0.42, 0.82, 1.0, 1.0);

uniform float wall_metallic : hint_range(0.0, 1.0) = 0.20;
uniform float wall_roughness : hint_range(0.0, 1.0) = 0.82;
uniform float bay_width = 2.6;
uniform float floor_height = 3.4;
uniform float lit_ratio : hint_range(0.0, 1.0) = 0.30;
uniform float emission_strength : hint_range(0.0, 4.0) = 1.55;
uniform float building_seed = 11.0;

varying vec3 v_local_pos;
varying vec3 v_local_nrm;

void vertex() {
	v_local_pos = VERTEX;
	v_local_nrm = NORMAL;
}

void fragment() {
	// Roofs and undersides stay dark non-emissive architectural concrete/steel
	if (abs(v_local_nrm.y) > 0.5) {
		ALBEDO = wall_color.rgb * 0.78;
		METALLIC = wall_metallic;
		ROUGHNESS = 0.88;
		EMISSION = vec3(0.0);
	} else {
		float wall_u = 0.0;
		float face_id = 0.0;
		if (abs(v_local_nrm.x) > 0.5) {
			wall_u = v_local_pos.z + 200.0;
			face_id = v_local_nrm.x > 0.0 ? 1.0 : 2.0;
		} else {
			wall_u = v_local_pos.x + 200.0;
			face_id = v_local_nrm.z > 0.0 ? 3.0 : 4.0;
		}
		float wall_v = v_local_pos.y + 200.0;

		vec2 grid = vec2(wall_u / bay_width, wall_v / floor_height);
		vec2 cell = floor(grid);
		vec2 f = fract(grid);

		bool in_pane = (f.x > 0.16 && f.x < 0.84 && f.y > 0.22 && f.y < 0.78);
		if (!in_pane) {
			ALBEDO = wall_color.rgb;
			METALLIC = wall_metallic;
			ROUGHNESS = wall_roughness;
			EMISSION = vec3(0.0);
		} else {
			float h = fract(sin(dot(cell + vec2(face_id * 17.3, building_seed), vec2(127.1, 311.7))) * 43758.5453);
			if (h < lit_ratio) {
				float tint_pick = fract(sin(dot(cell + vec2(building_seed, face_id * 29.1), vec2(269.5, 183.3))) * 19534.231);
				float lum_var = mix(0.72, 1.0, fract(h * 19.7));
				vec3 win_col = mix(lit_warm_color.rgb, lit_cool_color.rgb, step(0.45, tint_pick)) * lum_var;
				ALBEDO = win_col * 0.55;
				METALLIC = 0.05;
				ROUGHNESS = 0.25;
				EMISSION = win_col * emission_strength;
			} else {
				ALBEDO = dark_glass_color.rgb;
				METALLIC = 0.55;
				ROUGHNESS = 0.10;
				EMISSION = vec3(0.0);
			}
		}
	}
}

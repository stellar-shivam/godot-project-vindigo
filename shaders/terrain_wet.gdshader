shader_type spatial;
render_mode depth_draw_opaque, cull_back, specular_disabled, fog_disabled;

// MAX WET variant (high quality with puddles, rain ripples & reflection raymarching)
#define TERRAIN_WET 1
#include "res://shaders/inc/terrain_body.gdshaderinc"


shader_type spatial;
render_mode depth_draw_opaque, cull_back, specular_disabled, fog_disabled;

// LITE WET variant (potato preset / RTX-off in rain, optimal ALU with puddles)
#define TERRAIN_LITE 1
#define TERRAIN_WET 1
#include "res://shaders/inc/terrain_body.gdshaderinc"


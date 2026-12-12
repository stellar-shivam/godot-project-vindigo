shader_type spatial;
render_mode depth_draw_opaque, cull_back, specular_disabled, fog_disabled;

// TRIXEL WET variant (puddles/rain + 60-degree micro-facet 64x64 atlas)
#define TERRAIN_WET 1
#define TRIXEL_MODE 1
#include "res://shaders/inc/terrain_body.gdshaderinc"

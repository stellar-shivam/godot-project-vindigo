shader_type spatial;
render_mode depth_draw_opaque, cull_back, specular_disabled, fog_disabled;

// TRIXEL DRY variant (60-degree micro-facet 64x64 atlas, zero log2/exp2/dFdx/pow)
#define TRIXEL_MODE 1
#include "res://shaders/inc/terrain_body.gdshaderinc"

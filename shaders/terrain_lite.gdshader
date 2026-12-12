shader_type spatial;
render_mode depth_draw_opaque, cull_back, specular_disabled, fog_disabled;

// LITE DRY variant (potato preset / RTX-off, optimal ALU, zero puddle register pressure)
#define TERRAIN_LITE 1
#include "res://shaders/inc/terrain_body.gdshaderinc"


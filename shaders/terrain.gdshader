shader_type spatial;
render_mode depth_draw_opaque, cull_back, specular_disabled, fog_disabled;

// MAX DRY variant (high quality, zero puddle register pressure)
#include "res://shaders/inc/terrain_body.gdshaderinc"

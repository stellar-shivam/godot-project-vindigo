shader_type spatial;
render_mode depth_draw_opaque, cull_disabled, specular_disabled, fog_disabled;

#define GRASS_SHADED
#include "res://shaders/inc/grass_body.gdshaderinc"

shader_type spatial;
render_mode depth_draw_opaque, cull_disabled, unshaded, fog_disabled;

#define TRIXEL_MODE 1
#include "res://shaders/inc/leaves_clipmap_body.gdshaderinc"

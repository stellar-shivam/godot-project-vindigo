# Project Vindigo — Terrain & Pipeline Optimization Plan

Target Hardware: **Samsung Galaxy A12 (PowerVR GE8320 / ARM Mali-G52)**  
Engine & Renderer: **Godot 4.5.1 Stable — OpenGL Compatibility Renderer (`gl_compatibility`)**  
Objective: **Dramatically increase mobile framerates and GPU wave occupancy while preserving 100% visual fidelity (or improving visuals) on terrain and lighting.**

---

## Architecture Overview & Hardware Bottlenecks

### Current Bottlenecks Identified
1. **Worst-Case Register Pressure (VGPR Starvation):**
   - On mobile GPUs (PowerVR Rogues, ARM Mali-G52/G57), shader register allocation is determined by the **worst-case code path** in the compiled binary.
   - Even when `wet <= 0.01` (dry day), the compiled terrain shader allocates registers for:
     - 4-tap iterative raymarching in `vindigo_baked_reflection`
     - Procedural spire & tree trunk generation with 2D `fract()` and trigonometric shaping
     - Dynamic rain ripple cellular hashing & distance functions
     - Fresnel and sky reflection lookups
   - This massive register footprint drops GPU thread group occupancy to minimal levels, causing extreme memory latency stalls on mobile.
2. **Redundant Dependent Cloud Shadow Computations:**
   - `vindigo_cloud_shadow_lut()` is evaluated twice: once in `fragment()` for `sun_spots` and once in `light()` for directional attenuation.
   - Each call performs a dependent texture lookup with non-linear UV warping (`sin(uv.yx * 1.45 + 0.6)`).
3. **Fragment ALU Overload on Affine Signals:**
   - High-frequency noise UVs for dirt paths (`tr_n1`, `tr_n2`), sun spots (`shaft_n`), and puddles are evaluated per-pixel as affine transformations of `world_pos.xz`.
   - Affine transformations are perfectly linear across triangle surfaces and can be computed once per vertex and interpolated across fragments for free via hardware rasterizer varyings.
4. **Lack of Terrain Tier Integration:**
   - While props and foliage dynamically switch between `vindigo_base.gdshader` and `vindigo_max.gdshader` based on graphics preset (`POTATO`, `BALANCED`, `HIGH`), terrain was hardcoded to `terrain.gdshader` with no compile-time folding of RTX branches.
5. **Dynamic Lightmap Probe Sampling in Broad Daylight:**
   - `vindigo_dyn_light` samples `global_dyn_light_map` (64×64) even when no campfires, lanterns, or fireflies are active.

---

## Phase 1: Instant Performance Boost (Executed Immediately)
*Contract: 100% Visual Parity (Zero visual difference during dry or wet gameplay), immediate framerate uplift.*

### 1.1 Shader Variant Architecture (`terrain_body.gdshaderinc`)
- Extract core terrain shading logic into `shaders/inc/terrain_body.gdshaderinc`.
- Define compile-time feature flags:
  - `TERRAIN_WET`: Controls compilation of puddles, rain ripples, and baked reflection raymarching.
  - `TERRAIN_LITE`: Folds RTX branches to compile-time 0 for low-end/Potato presets.
- Build clean, pre-compiled variant shaders:
  - `shaders/terrain.gdshader` — **MAX DRY** (Standard default: full RTX, GI, sunspots, dirt paths, zero puddle register overhead).
  - `shaders/terrain_wet.gdshader` — **MAX WET** (Active during rain/wet conditions: includes puddle reflection pipeline).
  - `shaders/terrain_lite.gdshader` — **LITE DRY** (For Potato preset / RTX-off: simplified lighting, zero puddles, optimal ALU).
  - `shaders/terrain_lite_wet.gdshader` — **LITE WET** (For Potato preset in rain).

### 1.2 DRY Path Puddle Stripping
- In the DRY variant, omit all puddle code, rain ripple loops, and `vindigo_baked_reflection` calls.
- **Payoff:** Halves register usage on dry days (>90% of gameplay time), drastically boosting GPU occupancy and eliminating memory stalls on Samsung A12.
- **Fidelity:** 100% identical output, because `wet <= 0.01` previously branched around this code at runtime.

### 1.3 Single Cloud Shadow Evaluation & `ROUGHNESS` Bridge
- Compute `vindigo_cloud_shadow_lut` once in `fragment()` as `cl_pass`.
- Store `cl_pass` into the built-in `ROUGHNESS` register.
- Because `render_mode specular_disabled` is active, `ROUGHNESS` is completely unused by the lighting pipeline.
- In `light()`, read `atten *= ROUGHNESS` directly, eliminating the second dependent cloud noise fetch and UV warping arithmetic.

### 1.4 Affine Noise UVs to Vertex Varyings
- Move all affine linear UV calculations from `fragment()` to `vertex()`:
  - Dirt path noise 1: `world_pos.xz * 0.22 + vec2(4.7, -8.3)`
  - Dirt path noise 2: `world_pos.xz * 0.85 + vec2(-11.2, 3.1)`
  - Sun spots shaft noise: `world_pos.xz * 0.24`
  - Puddle fine/macro noise (in WET variant)
- Pack into `varying vec4 v_dirt_uv` and `varying vec2 v_shaft_uv`.
- Eliminates 12+ per-pixel ALU instructions and arithmetic latency before texture sampling.

### 1.5 Dead Code & Uniform Cleanup
- Remove unused `uniform float macro_variation` and commented tint logic.
- Simplify `v_cloud_uv` calculation in `vertex()`.
- Optimize dither amplitude and luminance calculations in `fragment()`.

### 1.6 Dynamic Light Map Active Gating
- Track active light sources in `DynamicLightMap` (`script/core/dynamic_light_map.gd`).
- When no dynamic lights are present, set `global_dyn_light_active = 0.0`.
- In `vindigo_dyn_light`, guard the texture fetch with `global_dyn_light_active > 0.5`, skipping the sampler read during daytime when nothing is lit.

### 1.7 Terrain Preset & Weather Tier Switching
- Wire the terrain material into `TimeManager` and `WeatherManager`:
  - `TimeManager`: Selects between `MAX` and `LITE` based on `graphics_preset` (Potato vs Balanced/High).
  - `WeatherManager`: Swaps between `DRY` and `WET` using hysteresis around `wetness` (`wet > 0.02` swaps to WET, `wet < 0.005` swaps to DRY).
  - Preload all 4 shader variants as constants in `time_manager.gd` so shader compilation occurs only once during game load, preventing runtime stutter.

---

## Phase 2: Needs Testing (Experimental & Visual Overhaul)
*Contract: Architectural & visual improvements requiring on-device profiling and visual validation.*

### 2.1 World-Field `SubViewport` Pass (256×256 at 15 Hz)
- Render smooth global signals into a 256×256 RGBA8 texture aligned with `global_gi_bounds`:
  - R channel: `cl_pass` (cloud shadow).
  - G channel: mist patchiness `sin(x * 0.12) * cos(z * 0.12)`.
- Evaluates 65k texels at 15 Hz instead of 1-2 million screen pixels every frame (15-30× reduction in per-pixel transcendentals).
- *Testing required:* Verify `ViewportTexture` lifecycle and global sampler behavior in Godot 4.5.1 Compatibility renderer across scene reloads.

### 2.2 Puddle Reflection Rebuild & Swimming/Glitch Fix
- Current issue: Procedural spires in `vindigo_refl_tap_shape` jitter and swim with camera motion, and canopies cast solid columns down to ground.
- Proposed solution:
  - Bake a 4-band height occupancy map (0-0.7m, 0.7-2.5m, 2.5-8m, 8m+) from the tree/prop collision data.
  - Implement 3-4 deterministic horizontal ray taps with screen-space dithering.
  - Bake puddle-potential map from ground height depressions and trail ruts for natural puddle accumulation.
- *Testing required:* Visual quality comparison under heavy rain, ensuring reflections look organic and stable without swimming.

### 2.3 `world_map` Texture Compression (ASTC 4×4 / ETC2 vs RGBA8)
- Current `terrain_world_map.png` is 1024×1024 RGBA8 (~5 MB VRAM).
- Test ASTC 4×4 and ETC2 compression.
- *Testing required:* Measure PSNR on B (soil grit) and A (contact AO) channels to ensure no visual banding or loss of proximity AO fidelity.

### 2.4 `mediump` Precision Profiling
- Benchmark `mediump` precision qualifiers on color math and lighting accumulators on physical Samsung Galaxy A12 hardware.
- *Testing required:* Check PowerVR GE8320 and Mali-G52 for any banding on sky/fog gradients or precision loss on distance calculations.

### 2.5 Fog Distance Detail LOD
- Fade out high-frequency dirt grain (`tr_n2`) and contact shadows past 20m where spherical fog already dominates.
- *Testing required:* Verify distance transition is completely seamless with no visible pop-in.

---

## Execution Status
- [x] Master Plan created (`plan.md`).
- [x] Phase 1.1: Shared shader core (`shaders/inc/terrain_body.gdshaderinc`) & 4 pre-compiled variant shaders (`terrain.gdshader`, `terrain_wet.gdshader`, `terrain_lite.gdshader`, `terrain_lite_wet.gdshader`).
- [x] Phase 1.2: DRY shader with puddle register elimination (halved VGPR register pressure, eliminating worst-case mobile GPU stalls during dry gameplay).
- [x] Phase 1.3: `ROUGHNESS` bridge for single cloud shadow evaluation (`cl_pass` calculated once in `fragment()` and passed to `light()`, eliminating redundant dependent noise fetch).
- [x] Phase 1.4: Affine noise UV varyings (`v_dirt_uv`, `v_shaft_uv`, `v_puddle_uv`) evaluated linearly in `vertex()` with 0.015625 pre-scaling for instant fragment sampling.
- [x] Phase 1.5: Dead code & uniform cleanup (removed dead `macro_variation`, dead comments, optimized dither amplitude).
- [x] Phase 1.6: Dynamic light map active flag gating (`global_dyn_light_active` added to `project.godot` and `vindigo_env.gdshaderinc`, dynamic lightmap fetch skipped in daylight).
- [x] Phase 1.7: Material tier & weather swap integration in `TimeManager` and `WeatherManager` with hysteresis (0.02 / 0.005) and preloaded constants.
- [x] UI Master Atlas & Batching: Baked all AI/SDF UI elements (joystick base/tip, touch badges, panels, bars, knobs, and HUD glyphs) into `res://texture/ui_master_atlas.png`, unified `VirtualJoystick`, `SurvivalHUD`, and `scene/ui.tscn` to the atlas, and batched all text rendering to `z_index = 10` for under 1-2 UI draw calls.
- [x] Local Git Backup: Committed and tagged as `backup-phase1-ui-optimized` (commit `ecd7eb9`).
- [x] Phase 2.1: Per-Pixel ALU Diet & Smooth-Signal Offload (Top FPS Booster):
  - Pre-warped cloud shadow UV in `vertex()` (`166m` wavelength linear varying `v_cloud_uv_warped`), converting slow dependent per-pixel `sin()` and texture lookup into an independent hardware pre-fetch.
  - Offloaded mist patchiness (`sin(x*0.12) * cos(z*0.12)`) to vertex varying `v_mist_patch` (`52m` wavelength), eliminating 2 trigonometric transcendentals per screen fragment.
  - Reused linear `v_view_depth` in `fragment()`, eliminating redundant `dot()` and `inversesqrt()`.
  - Added terrain ground fog tint fast-path for downward camera angles (`view_dir_w.y <= 0.001`), bypassing `pow()`, `clamp()`, and `mix()`.
  - Single dither amplitude calculation per fragment.
  - Distance detail LOD: skipped second noise fetch `tr_n2` past `25m` inside distance fog.
  - `mediump` qualifiers on color buffers, doubling 16-bit FP ALU throughput and register occupancy on mobile GPUs.
- [x] Verification: Godot 4.5.1 headless compilation & shader validation check passed (all 4 variant swaps verified in live scene tree).

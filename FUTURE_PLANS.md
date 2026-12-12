# Vindigo — Future Feature & Architecture Plans

> **Target Device:** Tecno Spark Go 1 KL4 · Mali-G57 MP1 · `gl_compatibility` GLES3  
> **Golden Rule:** Every added feature must have 0 measurable CPU/GPU frame overhead on Android.

---

## 🌐 1. Online Multiplayer (Internet Co-op)

> LAN Multiplayer is already functional via ENet (`network_manager.gd`, `cozy_multiplayer_ui.gd`). Internet connectivity requires addressing NAT/firewall traversal.

### Architecture Options
1. **Route A — Dedicated Lightweight Relay Server (Recommended):**
   - Host a lightweight GDScript / Python headless packet forwarder on a cheap VPS or Oracle Free Tier instance.
   - Clients connect via standard ENet directly to the relay IP.
   - HTTPS / REST room directory for matchmaking codes.
   - Mobile network friendly, strict packet rate limit (max 20 state packets/sec).
2. **Route B — WebRTC + STUN/TURN Signaling:**
   - Uses Godot's built-in `WebRTCMultiplayerPeer`.
   - Free Google STUN servers handle NAT punchthrough.
3. **Route C — Nakama / Managed Backend:**
   - Open source, provides auth, inventory, social hooks.

---

## 🏠 2. Tileable Householding System

### Architecture
- **Grid Placement:** `BuildingSystem` snapping tile prefabs onto modular coordinates.
- **Batched Rendering:** Floor, wall, and roof tiles share `shaders/vindigo_max.gdshader` / `shaders/vindigo_base.gdshader` in unified `MultiMeshInstance3D` chunks to prevent extra draw calls.
- **Physical Collision:** Simple box colliders placed only on active boundaries.
- **Pending Inputs:** Tile unit dimension confirmation (e.g. 2m or 4m) and runtime player placement vs. static world presets.

---

## 🎣 3. Long Fruit-Harvesting Pole (Item)

### Specification
- **Mesh / Asset:** Lightweight mesh (`scene/items/harvest_pole.tscn`) mapped to `vindigo_max` / `vindigo_base`.
- **Gesture Control (Mobile First):**
  - Detects `InputEventScreenDrag` on right half of touchscreen.
  - Controls stick aim vector relative to camera perspective.
- **Interaction & Hunger System:**
  - Raycast / sphere volume checks vs. fruit nodes on tree canopies (`TreeFruit_*`).
  - Upon dislodging fruit: player eats/collects fruit, adding food points to `player_survival.gd` via `add_food(amount)`.
- **Multiplayer Sync:**
  - `@rpc("any_peer", "call_local") func _rpc_harvest_fruit(tree_id: int, fruit_idx: int)` keeps tree states in sync across all peers.

---

## 🪣 4. Water Harvesting & Placeable Bucket (Item)

### Specification
- **Object State:** Empty, Rain Harvesting, Lake Filled.
- **Rain Gathering:**
  - If placed outdoors and `WeatherManager.rain_intensity > 0.2`, accumulates water over time.
- **Lake Filling:**
  - Manual interaction prompt when player stands near lake shoreline (`WaterSurface` bounds).
- **Placement & Network State:**
  - Placeable anywhere in the world using similar drop mechanics to `GlobalStickMMI`.
  - State synced via `@rpc("any_peer", "call_local")` for position, fill percentage, and water type.
  - Quenches thirst bar via `_survival.add_water(amount)`.

---

## 🦅 5. Ambient Birds (Zero-Overhead Shader Simulation)

### Specification
- Single `MultiMeshInstance3D` with 12-16 instances.
- **No CPU Process:** Zero physics, zero AI loops, zero delta updates.
- **GPU Vertex Pathing:**
  - All figure-8 flight loops, wing flapping, and altitude waves computed purely in `shaders/birds.gdshader`.
  - Distance cull & night cull collapses vertices to origin when outside fog distance or at night.
- Silhouette quad billboard rendering.

---

## 🛤️ 6. Dirt Paths (Shed & Well Foundation)

### Existing Tool Workflow
- Uses built-in `TerrainWorldMapBaker` (`script/tools/terrain_world_map_baker.gd`) and `terrain_path_painter` plugin.
- Direct painting onto `texture/terrain_world_map.png` Red channel (dirt path) and Green channel (trampled verge).
- Zero runtime overhead: `shaders/terrain.gdshader` samples this texture during standard terrain pass.
- Planned coordinates:
  - Shed site: `(60, y, 60)`
  - Well site: `(70, y, 55)`

---

## 🗺️ 7. 4x Terrain Expansion (Option A — Modular Outer Ring)

### Implementation
- Adds flat border chunks wrapping existing 12x12 grid (192m -> 384m = 4x area).
- Processed via `script/tools/terrain_expander.gd`.
- Bounded spatial batching through `TimeManager._batch_terrain_quadrants()` maintains draw call limits under 100 draws.


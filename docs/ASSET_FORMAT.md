# MoodGD Showroom - Asset Format Specification

MoodGD Showroom works strictly with native Godot 4.x assets. Assets never require proprietary base classes, studio addons, or studio-specific runtime libraries. Any valid asset remains directly usable in ordinary Godot 4.x projects.

## 1. Primary Format: Self-Contained `.tscn`

A single `.tscn` file (`format=3`) embedding all needed resources as `[sub_resource]` blocks:
- Meshes (`PrimitiveMesh`, `ArrayMesh`, procedural meshes)
- Textures (`NoiseTexture2D`, `GradientTexture2D`, embedded binary `Image` + `ImageTexture`)
- Materials (`StandardMaterial3D`, `ORMMaterial3D`, `ShaderMaterial`, `CanvasItemMaterial`)
- Shaders (`[sub_resource type="Shader"]`)
- Scripts (`[sub_resource type="GDScript"]`)
- Animations (`Animation`, `AnimationLibrary`, `AnimationPlayer`)
- Physics & collision shapes (`StaticBody3D`, `RigidBody3D`, `CollisionShape3D`, joints)
- Particles (`GPUParticles3D`, `CPUParticles3D`, `ParticleProcessMaterial`)
- Audio streams, lights, 2D nodes, and Control hierarchies

Self-contained `.tscn` files require no accompanying `manifest.json`, directory structure, or external Godot import step. They are loaded directly via `ResourceLoader.load(..., CACHE_MODE_IGNORE_DEEP)`.

## 2. Multi-File Asset Packages (Directory, Godot Project Scene, or `.zip`)

Recommended layout (include only what the asset uses):

```text
asset_name/
  asset_name.tscn      (primary entry scene, or declared via manifest.json entry_scene)
  manifest.json        (optional metadata)
  README.md            (optional documentation)
  scripts/             (external .gd or .cs scripts, including class_name helpers)
  models/              (external .glb / .gltf / .obj / .fbx)
  textures/            (external .png / .webp / .svg / .hdr)
  shaders/             (external .gdshader / .gdshaderinc)
  materials/           (external .tres)
  audio/               (external .wav / .ogg)
  resources/           (other .tres / .res)
  demo/                (optional demo .tscn scenes selectable in the top notch)
```

How MoodGD Showroom loads multi-file packages without modifying your source files:
1. Validates relative paths (or extracts `.zip` with Zip-Slip and size limits) into a temporary per-session workspace.
2. Runs Godot `--headless --import` inside the isolated workspace when raw external media requires Godot's import pipeline, and builds `.cs` sources with `dotnet build -c Release` when C# scripts are present.
3. Packs the prepared tree into a versioned virtual resource pack under `res://_pkg/<id>_r<rev>/`, rewriting `res://` strings and converting package `class_name` declarations into preloads so scripts resolve cleanly at runtime.
4. Mounts via `ProjectSettings.load_resource_pack()` and instantiates the primary or chosen demo scene.

## 3. Standalone 3D Models (`.glb` / `.gltf`)

Dropping a `.glb` or `.gltf` file wraps it in a lightweight package (including external buffers and textures for `.gltf`), imports it through Godot's native glTF pipeline, and opens it directly in the showroom.

## 4. Optional Asset & Room Metadata

Metadata is completely optional. Plain Godot scenes without metadata still import and load using inferred defaults.

### Embedded Asset Metadata (`.tscn`)

Attach a Dictionary on the root node under `metadata/moodgd` (also recognized: `metadata/smart_asset`, `metadata/smart_asset_studio`, `metadata/asset_meta`):

```ini
[node name="EnchantedChest" type="Node3D"]
metadata/moodgd = {
"name": "Enchanted Chest",
"id": "enchanted_chest",
"version": "1.0.0",
"description": "Interactive magical treasure chest",
"category": "props",
"type": "3D",
"tags": ["fantasy", "interactive"],
"license": "CC0",
"min_godot_version": "4.3",
"tested_godot_version": "4.7.2",
"compatible_renderers": ["forward_plus", "mobile", "gl_compatibility"],
"preview": {
"environment": "studio",
"auto_frame": true,
"auto_play": true,
"actions": [
{"label": "Open", "method": "open"},
{"label": "Close", "method": "close"}
]
}
}
```

### Custom Showroom Room Metadata (`.tscn`)

Any `.tscn` dropped into `showrooms/` (or loaded via **Load Room .tscn...**) with `metadata/moodgd_room` on its root node appears automatically in the Inspector **Room** tab:

```ini
[node name="MyCustomRoom" type="Node3D"]
metadata/moodgd_room = {
"id": "my_custom_room",
"name": "My Custom Room",
"description": "Custom lighting and backdrop stage"
}
```

Include a `Marker3D` or `Node3D` named `AssetSlot` if you want loaded 3D assets positioned at a custom anchor.

## 5. Portability States

MoodGD Showroom distinguishes four portability states:
- `self_contained`: Zero serialized `ext_resource` entries and zero executable scripts.
- `self_contained_static_only`: Zero serialized `ext_resource` entries, but scripts exist; static inspection cannot guarantee scripts will not call `load()` or `FileAccess` dynamically at runtime.
- `external_dependencies`: Multi-file package or scene referencing external `res://` files that resolve cleanly.
- `broken_references`: One or more serialized references are missing on disk.

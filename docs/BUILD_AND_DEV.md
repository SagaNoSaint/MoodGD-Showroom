# MoodGD Showroom - Build, Development & Modular Architecture

## Modular Frontend / Backend Architecture

MoodGD Showroom enforces a clean boundary inside `godot/_studio/` so the frontend UI and backend engine can be edited, restyled, tested, or replaced independently:

```text
godot/_studio/
  main.tscn / main.gd                Thin composition root (wires Backend <-> Frontend + CLI/worker modes)
  shared/
    studio_contracts.gd              Pure DTO helpers, constants, Variant <-> JSON codecs (no UI, no I/O)
    diag_harness.gd                  Standard diagnostic/capture/perf CLI parser
  dotnet/
    CSharpAssetBridge.cs             Dynamic AssemblyLoadContext loader for external C# asset scripts
    GifEncoder.cs                    Zero-dependency parallel GIF89a encoder
  backend/                           ZERO frontend/Control/Theme references; runs & tests headlessly
    studio_backend.gd                Single Backend Facade + Event Bus signals
    settings_store.gd                Persistent settings and per-session temp directory owner
    tscn_parser.gd                   Static .tscn parser (never executes scripts)
    metadata_resolver.gd             Root metadata + manifest.json + structural inference
    security_guard.gd                Safe ZIP extraction, API Bearer auth & write-path allowlist
    library_manager.gd               Persistent library index, favorites, tags, presets, export
    scene_dependency_bundler.gd      Crawls loose project .tscn files into portable ZIP packages
    model_bundler.gd                 Wraps standalone .glb / .gltf files for native Godot import
    package_importer.gd              Single .tscn, directory, ZIP, and C# build preparation + class_name rewrite
    scene_loader.gd                  Direct self-contained loader + mounted multi-file package loader
    preview_stage.gd                 Live SubViewport stage (2D/3D, camera, environments, showrooms, overlays)
    room_camera_collider.gd          5-ray frustum camera wall-slide with world-log bend inversion
    pixel_pass_effect.gd             Depth-aware post-transparent CompositorEffect for Pixel Pass
    turntable_service.gd             Live spin and GIF / MP4 / sprite sheet turntable recorder
    preview_process_manager.gd       Isolated child worker probe, Godot CLI --import, detached window
    property_inspector_service.gd    Exported property discovery, defaults, live edit/reset
    shader_inspector_service.gd      Material, texture dimension, and shader uniform service
    interaction_service.gd           Animations, declared action validation/invocation, signal monitor
    diagnostics_service.gd           Structured error/warning/signal/validation store
    validator_service.gd             Asset validation suite
    automation_server.gd             Localhost 127.0.0.1 authenticated HTTP/JSON API server
    shaders/                         Procedural floor grid and radial chromatic aberration shaders
  showrooms/                         Built-in showrooms (Warehouse Hall, Holo Space, Trophy, 2.5D rig + backdrops)
  frontend/                          ZERO filesystem/parser/subprocess/HTTP logic; binds ONLY to StudioBackend
    studio_shell.gd                  Full-screen viewport host, notch docks, drag-and-drop, Snapshot Mode, Clean View
    theme/                           Matte-black studio theme, glass & screen-corner shaders
    widgets/                         GlassDock, GlyphIcon, LoadingCircle, SnapshotOverlay, TurntableFlyout, WipeOverlay
    panels/                          TopBar, ViewportPanel, InspectorPanel, LibraryPanel, Light/Lens flyouts
    dialogs/modal_dialogs.gd         Native Windows file, folder, and save dialogs
```

### Resource Path Isolation
All studio scripts live under `res://_studio/`, preventing path collisions when mounting multi-file asset packs into `res://_pkg/<id>_r<rev>/`.

## Prerequisites

- **Godot 4.7.2 (.NET / Mono)** with matching Windows Desktop export templates.
- **.NET 8 SDK** (required to compile `godot/MoodGDShowroom.csproj` and any imported C# assets).
- **Python 3.10+** (optional, only for running `cli/studio_cli.py`).

## Building & Exporting

1. Open `godot/project.godot` in Godot 4.7.2 .NET.
2. Copy `godot/export_presets.cfg.example` to `godot/export_presets.cfg` if needed (a clean default Windows Desktop preset is already included).
3. Export the **Windows Desktop** preset to `build/windows/MoodGDShowroom.exe`, or run from the command line:

```powershell
godot --headless --path godot --import
godot --headless --path godot --export-release "Windows Desktop" "../build/windows/MoodGDShowroom.exe"
```

4. Keep `showrooms/`, `demo_assets/`, `LICENSE`, and `THIRD_PARTY_LICENSES.txt` alongside `MoodGDShowroom.exe`, `MoodGDShowroom.pck`, and `data_MoodGDShowroom_windows_x86_64/` when distributing a build.

## Running the Built-In Self-Test Suite

The exported binary and source project include an automated self-test suite (`godot/tests/self_test.gd`):

```powershell
godot --path godot -- --no-joypad --no-api --selftest-file="C:/Temp/moodgd_selftest.json"
```

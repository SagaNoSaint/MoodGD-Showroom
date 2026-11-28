# MoodGD Showroom - Application Guide

MoodGD Showroom is a standalone Windows 11 viewer and showroom for native Godot assets, built in Godot 4.7.2 (GDScript + .NET, Forward+). It imports self-contained `.tscn` files, scenes from existing Godot projects, multi-file packages, ZIPs, and `.glb` / `.gltf` models, and runs them live: scripts, shaders, animations, particles, physics, audio, 2D or 3D.

## Core Workflow

1. **Import an asset:** Click the top notch's **Import** button (`.tscn`, `.glb`, `.gltf`, `.zip`), the **Folder** button (multi-file directory), or drag and drop files directly onto the window. Loose `.tscn` files from a Godot project are automatically crawled for dependencies (scripts, `class_name` helpers, shaders and `#include`s, textures, models, `.import` sidecars, C# sources) and packed into a temporary portable package. Models are wrapped and imported via Godot's native importer. An in-app loading circle displays progress while imports and loads run on background worker threads.
2. **Explore & style:** Orbit, zoom, and pan the live asset in the full-screen viewport, switch between Standard and Isometric camera presets, adjust lighting, toggle overlays, or enable Pixel Pass, Lens Aberration, and style lenses.
3. **Stage it in a showroom:** Switch between built-in rooms (**Studio Grid**, **Warehouse Hall**, **Holo Space**, **Trophy**) and external 2.5D diorama rooms (**2.5D Coastal Cliff**, **2.5D Gorge Bridge**, **2.5D Gothic Veranda**, **2.5D Storefronts**, **2.5D Sun Terrace**), or load any custom `.tscn` room.
4. **Capture:** Enter **Snapshot Mode** from the bottom dock to frame aspect-ratio crops (with optional **Transparent Background** PNG output), record a turntable **GIF**, **MP4**, or **Sprite Sheet**, or toggle **Clean View** (`F11`) for UI-free recording.
5. **Reload & export:** Press `F5` to re-import from the original file after editing it externally; **Export** writes the original asset (or a portable ZIP for auto-bundled scenes).

Derived files (bundles, extracted packages, import workspaces, C# builds) live in a per-session temp directory and are cleaned up on exit. Only your library index, presets, settings, captures, and exports persist.

## Interface

The viewport fills the full window. Panels share a dark matte notch aesthetic attached flush to the screen edges:

- **Top Notch:** Symbolic icon buttons with tooltips: Import, Folder, format (`TSCN` / `PKG` / `ZIP`) and dimension (`3D` / `2D`) badges, demo-scene switcher (when a package includes `demo/*.tscn`), Reload (`F5`), Validate, Export, Isolated Window (launches the asset in a separate crash-monitored process), panel visibility toggles, and Clean View (`F11`).
- **Left Panel (Tool Rail):** Icon buttons with tooltips: Move and Rotate gizmos, Grid, Ground plane, Bounding box, Wireframe, Collision shapes, Scene UI toggle, Light flyout (FOV, exposure, sun, ambient, shadows, single key light, bloom, background color, Save Preset), Style Lenses flyout, Turntable Capture flyout, and A/B Wipe compare. Retracts upward into a compact tab.
- **Right Panel (Inspector):**
  - **Settings:** Declared scene Action buttons, Camera controls (**Standard**, **Isometric** 2:1 orthographic quarter-turn, and **No-Clip** wall-collision toggle), **Size** slider + quick scale buttons (`0.25x` to `4.0x`), **Turn** slider + `+90`, **Floor**, **Center**, header **Reset**, **Pixel Pass** (depth-aware block pixelation, `OFF` to `8x`), and **Lens Aberration** (`OFF` to `100%`).
  - **Room:** Room selector list, **Load Room .tscn...**, and live room settings with a single **Reset** button.
- **Bottom Dock:** Asset picker chip (name and library count; opens a searchable list showing each asset's original path with right-click actions for Load, Reload, Validate, Clean-Project Validate, Favorite, Tags, Export, Reveal Source, and Remove), **Spin** speed dropdown (`OFF`, `Slow`, `Normal`, `Fast`), **Projection** dropdown (`Perspective`, `Orthographic`), and **Snapshot Mode** button.
- **Snapshot Mode:** Hides all regular HUD chrome while keeping camera orbit/pan/zoom/F/R live. A top bar selects aspect ratios (`16:9`, `16:10`, `4:3`, `3:2`, `5:4`, `1:1`, `4:5`, `9:16`) with live output resolution readout over a darkened viewfinder crop border and center focus circle. The bottom bar holds **Back**, a centered shutter button (flashes white and saves the cropped PNG directly into `<program_dir>/Snapshots/`), and the **Transparent Background** toggle.
- **Window & Corners:** Top-left glass FPS pill, bare minimize/windowed/close symbols top-right, and subtle rounded screen corners. Starts borderless fullscreen; in windowed mode, drag the top band to move, drag edges/corners to resize, or double-click the top band to return to fullscreen.

## Viewport Controls

- **Left-drag:** Orbit (3D) or pan (2D).
- **Right-drag / Middle-drag / Shift + Left-drag:** Pan.
- **Mouse wheel:** Zoom.
- Clicks and drags over an asset's own `CanvasLayer` UI panels route to the asset instead of orbiting the camera.
- **`F`:** Frame active asset.
- **`R`:** Return to 25 m reference view (2.5D rooms).
- **`Space`:** Pause / resume simulation.
- **`F5`:** Reload active asset from disk.
- **`F11`:** Toggle Clean View.
- **`Esc`:** Close library popover, exit Clean View, end A/B wipe, or cancel turntable capture.

## Command-Line Flags

Launch `MoodGDShowroom.exe` with optional flags:

- `--data-dir=<abs path>`: Store library, settings, presets, and captures in a custom directory instead of `%APPDATA%\Godot\app_userdata\MoodGD Showroom`.
- `--api-port=<port>` (default `49152`), `--api-token=<token>`, `--no-api`: Configure or disable the localhost automation server.
- `--preload-dir=<abs dir>`: Add all supported assets in a folder to the library on startup.
- `--load=<abs path>` or `--load-demo-asset=<filename>`: Import and open an asset on startup.
- `--showroom=none|warehouse|holo|trophy|<abs .tscn>`, `--backdrop=<preset>`: Start in a specific showroom and 2.5D backdrop preset.
- `--pixel=<1-8>`: Start with Pixel Pass enabled (`1` = off).
- `--camera-preset=standard|isometric`, `--clean-view`, `--snapshot-mode`, `--snapshot-ratio=<id>`, `--open=library,light,turntable,lens`, `--panels=none|left,right,bottom`, `--inspector-tab=transform|showroom`, `--no-ui`: Start in a specific UI state.
- `--still=<t>`, `--capture=<abs png>`, `--capture-frames=<n>`, `--perf=<n> --perf-file=<abs json>`, `--ready-file=<abs json>`, `--selftest-file=<abs json>`: Headless/automated capture and diagnostic modes.

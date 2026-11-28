# MoodGD Showroom

A standalone Windows 11 viewer and 2.5D showroom for native Godot assets. Drop in a self-contained `.tscn`, a scene from an existing Godot project, a multi-file `.zip` package, or a `.glb` / `.gltf` model and stage it live with custom rooms, stylized lenses, turntable capture, and a dedicated Snapshot Mode.

![MoodGD Showroom - Purple Eclipse Tuner in 2.5D Storefronts](media/hero-storefronts-eclipse.png)

## Download (Windows 64-bit)

1. Open the [**Releases**](../../releases/latest) page and download **`MoodGD-Showroom-v1.0.0-win64.zip`**.
2. Extract the ZIP to any folder (keep `MoodGDShowroom.exe`, `MoodGDShowroom.pck`, `data_MoodGDShowroom_windows_x86_64/`, `showrooms/`, and `demo_assets/` together).
3. Run **`MoodGDShowroom.exe`**.

> **Windows SmartScreen note:** Because this indie executable is not code-signed, Windows SmartScreen may show a warning on first launch. Click **More info** -> **Run anyway**, or build from source below.

**Requirements:** Windows 10/11 (64-bit) with a Vulkan-capable GPU (Godot 4.7.2 Forward+). Optional: `ffmpeg` on your `PATH` only if you want MP4 turntable export (GIF and sprite sheets work with zero external dependencies), and the .NET 8 SDK only if you import external C# (`.cs`) asset projects.

---

## Highlights

- **Native Godot loading without modifying your source files:** Opens self-contained `.tscn` files directly, auto-bundles loose scenes from Godot projects (scripts, `class_name` helpers, shaders, `#include`s, textures, C# sources, `.import` sidecars), and imports `.glb` / `.gltf` models through Godot's native importer.
- **Atmospheric Showroom Rooms:** Switch between **Studio Grid**, **Warehouse Hall**, **Holo Space**, **Trophy**, and five built-in 2.5D diorama rooms (**2.5D Coastal Cliff**, **2.5D Gorge Bridge**, **2.5D Gothic Veranda**, **2.5D Storefronts**, **2.5D Sun Terrace**), or load any custom `.tscn` room of your own.
- **2.5D Miniature Rig & World-Log Curvature:** Toy-depth tilt-shift DOF, warm/cool mood presets, smooth camera wall-slide (with a `No-Clip` toggle), proximity fade, and vertex world-log curvature that bends both the backdrop and your loaded 3D asset.
- **Snapshot Mode:** Dedicated viewfinder mode that hides all HUD chrome, frames exact aspect ratios (`16:9`, `16:10`, `4:3`, `3:2`, `5:4`, `1:1`, `4:5`, `9:16`) with a darkened crop mask and shutter flash, supports one-click **Transparent Background** PNG capture, and saves straight into a local `Snapshots/` folder next to the program.
- **Stylized Post & Camera Controls:** Live **Pixel Pass** (depth-aware compositor effect that pixelates geometry without blurring the UI), **Lens Aberration**, color/CRT/dither/outline style lenses, **Standard** and **Isometric** (2:1 orthographic quarter-turn) camera presets, Move/Rotate gizmos, and an interactive **A/B Wipe** comparison slider.
- **Turntable Capture:** Live spin (`Slow`, `Normal`, `Fast`) plus one-click export to **GIF** (built-in parallel GIF89a encoder), **MP4** (via `ffmpeg`), or **Sprite Sheet** (`8` / `16` / `32` angles).
- **Local Automation API & CLI:** Authenticated localhost HTTP/JSON API (`127.0.0.1`) plus a zero-dependency Python client in [`cli/studio_cli.py`](cli/studio_cli.py).

---

## Gallery

| Holo Space + Pixel Pass (2x) + Lens Aberration | 2.5D Coastal Cliff in Isometric Mode |
|---|---|
| ![Red Vending Machine in Holo Space](media/holo-space-vending.png) | ![Roman Warrior on 2.5D Coastal Cliff](media/coastal-cliff-isometric.png) |

| 2.5D Gorge Bridge + Room Inspector & Move Gizmo | Snapshot Mode (16:10 Crop + Transparent BG) |
|---|---|
| ![Vigil Gargoyle on 2.5D Gorge Bridge](media/gorge-bridge-rooms.png) | ![Nasacore Deep-Space Orbiter in Snapshot Mode](media/snapshot-mode-orbiter.png) |

---

## Controls & Shortcuts

| Input | Action |
|---|---|
| **Left-drag** | Orbit camera (3D) or pan (2D) |
| **Right-drag / Middle-drag / Shift + Left-drag** | Pan camera |
| **Mouse wheel** | Zoom |
| **`F`** | Frame active asset |
| **`R`** | Return to 25 m reference view (2.5D rooms) |
| **`Space`** | Pause / resume simulation |
| **`F5`** | Reload active asset from original file on disk |
| **`F11`** | Toggle Clean View (hides all UI) |
| **`Esc`** | Close popover, exit Clean View, end A/B wipe, or cancel turntable capture |

---

## Bundled Demo Assets

Six procedural sample scenes are included in `demo_assets/` so you can try the showroom right away:

- `nasacore_orbiter.tscn` - Nasacore Deep-Space Orbiter
- `purple_eclipse.tscn` - Purple Eclipse Tuner
- `red_vending_machine.tscn` - Red Vending Machine
- `retro_parking_tower.tscn` - Retro Parking Tower
- `roman_warrior.tscn` - Roman Warrior
- `vigil_gargoyle.tscn` - Vigil Gargoyle

---

## Documentation

- [Application Guide](docs/APPLICATION.md) - UI layout, workflow, controls, and CLI flags
- [Asset Format Specification](docs/ASSET_FORMAT.md) - Self-contained `.tscn`, multi-file packages, and optional `metadata/moodgd`
- [Automation & CLI](docs/AUTOMATION.md) - Localhost HTTP/JSON API and `cli/studio_cli.py`
- [Build & Architecture](docs/BUILD_AND_DEV.md) - Building from source and frontend/backend module layout
- [Limitations & Security](docs/LIMITATIONS.md) - Renderer notes, process isolation, and material limits

---

## Building from Source

1. Install **Godot 4.7.2 (.NET / Mono)** with matching Windows Desktop export templates and the **.NET 8 SDK**.
2. Open [`godot/project.godot`](godot/project.godot) in Godot 4.7.2 .NET.
3. Run the project directly from the editor, or export using the **Windows Desktop** preset (see [`godot/export_presets.cfg.example`](godot/export_presets.cfg.example)).

---

## License & Credits

Released under the [MIT License](LICENSE) by **SagaNoSaint**.
See [CREDITS.md](CREDITS.md) and [THIRD_PARTY_LICENSES.txt](THIRD_PARTY_LICENSES.txt) for bundled assets, fonts, and runtime attributions.

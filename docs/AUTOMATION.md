# MoodGD Showroom - Agent Automation & CLI Documentation

MoodGD Showroom exposes a localhost HTTP/JSON API so external scripts and tools can import assets, switch rooms, control the camera, capture snapshots or turntables, and run validation without GUI mouse automation.

## Connection & Security

- **Binding:** Localhost only (`127.0.0.1`). Not exposed to external network interfaces.
- **Authentication:** Every HTTP request requires `Authorization: Bearer <token>` (or `X-Studio-Token: <token>`).
- **Session discovery:** On startup, MoodGD Showroom writes `<data_dir>/api_session.json`:
  ```json
  {
    "host": "127.0.0.1",
    "port": 49152,
    "token": "<32-hex-token>",
    "pid": 12345,
    "started_at": "2026-11-28T12:00:00Z",
    "base_url": "http://127.0.0.1:49152/api/v1"
  }
  ```
  Default `<data_dir>` on Windows is `%APPDATA%\Godot\app_userdata\MoodGD Showroom\studio_data` (or the folder passed via `--data-dir=<abs>`).
- **Restricted filesystem writes:** `screenshot`, `capture/turntable`, and `export` only write inside directories listed in `settings.json`'s `allowed_automation_dirs` (by default `<data_dir>/captures` and `<data_dir>/exports`). Traversal (`..`) or writes outside authorized roots return HTTP `403`.

## Explicit Readiness States

Every response returns a structured JSON envelope:
```json
{
  "ok": true,
  "command": "load",
  "state": "ready",
  "data": { ... },
  "error": null
}
```
Render-affecting commands (`load`, `reload`, `camera/set`, `camera/frame`, `environment/set`, `property/set`, `shader/set`, `action/invoke`, `animation/seek`, `simulation/reset`, `screenshot`) await actual frame completion (`RenderingServer.frame_post_draw` on GPU runs, or `process_frame` in headless runs) before returning.

## HTTP API Reference (`POST /api/v1/<command>`)

| Command | Payload JSON | Description |
|---|---|---|
| `status` | `{}` | Studio version, active asset, camera, environment, showroom, simulation, API status |
| `import` | `{"path": "<abs>"}` | Import `.tscn` (auto-bundling if non-self-contained), `.glb`/`.gltf`, `.zip`, or directory |
| `bundle` | `{"path": "<abs .tscn>", "output": "<abs .zip>", "asset_id": ""}` | Crawl a non-self-contained `.tscn` and pack resolved dependencies into a portable ZIP |
| `list` | `{"search": "", "category": "", "tag": "", "favorites_only": false, "sort": "recent"}` | Query library entries |
| `inspect` | `{"asset_id": "<id>"}` | Static parse info, metadata, portability, and (if loaded) live technical/property/shader/action inspection |
| `load` | `{"asset_id": "<id>", "scene_path": ""}` | Load asset into live PreviewStage (optional demo `scene_path`) |
| `reload` | `{"asset_id": "<id>"}` | Re-import source from disk and reload cleanly |
| `unload` | `{}` | Unload active asset and reset stage |
| `camera/set` | `{"view": "iso", "yaw_deg": 45, "pitch_deg": 20, "distance": 3.5, "target": {"x":0,"y":1,"z":0}, "fov": 45, "orthographic": false, "noclip": false}` | Configure 3D or 2D viewport camera |
| `camera/frame` | `{"node_path": "."}` | Auto-frame camera to active asset bounds without rescaling |
| `camera/reference` | `{}` | Return camera to active showroom reference view (25 m view in 2.5D rooms) |
| `camera/preset` | `{"preset": "standard" \| "isometric"}` | Switch between perspective Standard and 2:1 orthographic Isometric presets |
| `turntable/spin` | `{"enabled": true, "speed": "normal"}` | Start/stop live turntable rotation (`slow`, `normal`, `fast`) |
| `capture/turntable` | `{"path": "...", "format": "gif" \| "mp4" \| "sheet", "frames": 72, "fps": 24}` | Record a full turntable loop (GIF and sprite sheets are built-in; MP4 requires `ffmpeg`) |
| `environment/set` | `{"preset": "studio", "exposure": 1.0, "pixel_size": 1, "chromatic_aberration": 0.0, ...}` | Configure preview lighting, pixel pass, lens aberration, and overlays |
| `showroom/list` | `{}` | List built-in, auto-discovered, and saved custom `.tscn` showrooms |
| `showroom/set` | `{"showroom": "trophy"}` or `{"path": "<abs .tscn>"}` | Switch active showroom `.tscn` |
| `showroom/set_backdrop` | `{"backdrop": "storefronts"}` | Switch active 2.5D backdrop preset |
| `showroom/properties` | `{}` | List editable `@export` properties on the active showroom |
| `showroom/set_property` | `{"name": "bend_amount", "value": 0.4}` | Modify a live showroom property |
| `showroom/reset_properties` | `{}` | Restore active showroom properties to defaults |
| `property/list` / `get` / `set` / `reset` | `{"name": "...", "value": ..., "node_path": "."}` | Inspect or edit exported properties on the loaded asset |
| `shader/list` / `get` / `set` | `{"name": "...", "value": ..., "material_id": ""}` | Inspect or edit shader uniforms on the loaded asset |
| `action/list` / `invoke` | `{"method": "...", "args": []}` | List or invoke declared `metadata/moodgd` preview actions |
| `animation/play` / `seek` | `{"animation": "...", "speed": 1.0, "time": 0.5}` | Control `AnimationPlayer` clips |
| `simulation/play` / `pause` / `reset` | `{"speed": 1.0}` | Control live preview simulation |
| `screenshot` | `{"path": "<authorized abs png>", "transparent": false}` | Capture live viewport PNG (requires GPU) |
| `diagnostics` | `{}` | Return script/shader/resource errors, warnings, signal events, and last validation report |
| `validate` | `{"asset_id": "<id>", "isolated_probe": true, "clean_project": false}` | Run validation pipeline and return structured report |
| `export` | `{"asset_id": "<id>", "path": "<authorized abs path>"}` | Export original unmodified asset in native format |

## CLI Client (`cli/studio_cli.py`)

Use the stdlib-only Python client in `cli/studio_cli.py` (auto-reads `api_session.json` while MoodGD Showroom is running):

```bash
python cli/studio_cli.py status
python cli/studio_cli.py import "demo_assets/purple_eclipse.tscn"
python cli/studio_cli.py list
python cli/studio_cli.py inspect purple_eclipse
python cli/studio_cli.py load purple_eclipse
python cli/studio_cli.py camera set --view front --distance 3.5
python cli/studio_cli.py environment set --preset dark
python cli/studio_cli.py screenshot
python cli/studio_cli.py diagnostics
python cli/studio_cli.py validate purple_eclipse --clean-project
python cli/studio_cli.py export purple_eclipse
```

## Non-Interactive Batch Mode

For headless or single-shot pipelines without running a persistent GUI instance:
```bash
MoodGDShowroom.exe --headless -- --data-dir "<dir>" --batch-api "<requests.json>" --batch-out "<results.json>"
```
Where `<requests.json>` is a JSON array of `{"command": "...", "payload": {...}}` objects executed sequentially with explicit readiness between steps.

#!/usr/bin/env python3
"""External agent CLI client for MoodGD Showroom localhost HTTP/JSON automation API."""
import argparse
import json
import os
import sys
import urllib.error
import urllib.request
from pathlib import Path


def find_session(data_dir: str | None) -> dict:
    candidates = []
    if data_dir:
        candidates.append(Path(data_dir) / "api_session.json")
    appdata = os.environ.get("APPDATA", "")
    if appdata:
        candidates.append(Path(appdata) / "Godot" / "app_userdata" / "MoodGD Showroom" / "studio_data" / "api_session.json")
    for c in candidates:
        if c.is_file():
            return json.loads(c.read_text(encoding="utf-8"))
    return {}


def parse_value(raw: str):
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        return raw


def call_api(base_url: str, token: str, route: str, payload: dict) -> tuple[int, dict]:
    url = f"{base_url.rstrip('/')}/{route.lstrip('/')}"
    body = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=body,
        method="POST",
        headers={
            "Content-Type": "application/json",
            "Authorization": f"Bearer {token}",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=300) as resp:
            return resp.status, json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        raw = e.read().decode("utf-8", errors="replace")
        try:
            return e.code, json.loads(raw)
        except json.JSONDecodeError:
            return e.code, {"ok": False, "error": raw}
    except Exception as e:
        return 0, {"ok": False, "error": str(e)}


def main() -> int:
    parser = argparse.ArgumentParser(prog="studio", description="MoodGD Showroom Automation CLI")
    parser.add_argument("--url", default="", help="Override API base URL (default from api_session.json)")
    parser.add_argument("--token", default="", help="Override Bearer token (default from api_session.json)")
    parser.add_argument("--data-dir", default="", help="Custom MoodGD Showroom data dir containing api_session.json")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_imp = sub.add_parser("import")
    p_imp.add_argument("path")

    p_bnd = sub.add_parser("bundle")
    p_bnd.add_argument("scene_path")
    p_bnd.add_argument("output_zip")
    p_bnd.add_argument("--asset-id", default="")

    p_list = sub.add_parser("list")
    p_list.add_argument("--search", default="")
    p_list.add_argument("--category", default="")
    p_list.add_argument("--tag", default="")

    p_insp = sub.add_parser("inspect")
    p_insp.add_argument("asset_id", nargs="?", default="")

    p_trust = sub.add_parser("trust")
    p_trust.add_argument("asset_id")
    p_trust.add_argument("--persistent", action="store_true")

    p_load = sub.add_parser("load")
    p_load.add_argument("asset_id")
    p_load.add_argument("--scene", default="")
    p_load.add_argument("--trust", action="store_true")

    p_rel = sub.add_parser("reload")
    p_rel.add_argument("asset_id", nargs="?", default="")

    sub.add_parser("unload")
    sub.add_parser("status")

    p_cam = sub.add_parser("camera")
    cam_sub = p_cam.add_subparsers(dest="subcmd", required=True)
    p_cs = cam_sub.add_parser("set")
    p_cs.add_argument("--view", default="")
    p_cs.add_argument("--yaw-deg", type=float)
    p_cs.add_argument("--pitch-deg", type=float)
    p_cs.add_argument("--distance", type=float)
    p_cs.add_argument("--fov", type=float)
    p_cs.add_argument("--ortho", choices=["true", "false"])
    p_cs.add_argument("--noclip", choices=["true", "false"])
    p_cf = cam_sub.add_parser("frame")
    p_cf.add_argument("--node", default=".")
    cam_sub.add_parser("reference")
    p_cp = cam_sub.add_parser("preset")
    p_cp.add_argument("preset", choices=["standard", "isometric"])

    p_env = sub.add_parser("environment")
    env_sub = p_env.add_subparsers(dest="subcmd", required=True)
    p_es = env_sub.add_parser("set")
    p_es.add_argument("--preset", default="")
    p_es.add_argument("--exposure", type=float)
    p_es.add_argument("--sun-energy", type=float)
    p_es.add_argument("--ambient-energy", type=float)
    p_es.add_argument("--grid", choices=["true", "false"])
    p_es.add_argument("--ground", choices=["true", "false"])
    p_es.add_argument("--wireframe", choices=["true", "false"])
    p_es.add_argument("--bbox", choices=["true", "false"])
    p_es.add_argument("--collision", choices=["true", "false"])
    p_es.add_argument("--chromatic-aberration", type=float)
    p_es.add_argument("--showroom", default="")

    p_room = sub.add_parser("showroom")
    room_sub = p_room.add_subparsers(dest="subcmd", required=True)
    room_sub.add_parser("list")
    p_rs = room_sub.add_parser("set")
    p_rs.add_argument("target", help="none, warehouse, holo, or path to a .tscn showroom")
    room_sub.add_parser("properties")
    p_rsp = room_sub.add_parser("set-property")
    p_rsp.add_argument("name")
    p_rsp.add_argument("value")
    room_sub.add_parser("reset")

    p_prop = sub.add_parser("property")
    prop_sub = p_prop.add_subparsers(dest="subcmd", required=True)
    p_pl = prop_sub.add_parser("list")
    p_pl.add_argument("--node", default=".")
    p_pg = prop_sub.add_parser("get")
    p_pg.add_argument("name")
    p_pg.add_argument("--node", default=".")
    p_ps = prop_sub.add_parser("set")
    p_ps.add_argument("name")
    p_ps.add_argument("value")
    p_ps.add_argument("--node", default=".")

    p_sh = sub.add_parser("shader")
    sh_sub = p_sh.add_subparsers(dest="subcmd", required=True)
    sh_sub.add_parser("list")
    p_sg = sh_sub.add_parser("get")
    p_sg.add_argument("name")
    p_sg.add_argument("--material", default="")
    p_ss = sh_sub.add_parser("set")
    p_ss.add_argument("name")
    p_ss.add_argument("value")
    p_ss.add_argument("--material", default="")

    p_act = sub.add_parser("action")
    act_sub = p_act.add_subparsers(dest="subcmd", required=True)
    act_sub.add_parser("list")
    p_ai = act_sub.add_parser("invoke")
    p_ai.add_argument("method")
    p_ai.add_argument("--args", default="")

    p_an = sub.add_parser("animation")
    an_sub = p_an.add_subparsers(dest="subcmd", required=True)
    p_ap = an_sub.add_parser("play")
    p_ap.add_argument("animation", nargs="?", default="")
    p_ap.add_argument("--speed", type=float, default=1.0)
    p_as = an_sub.add_parser("seek")
    p_as.add_argument("time", type=float)
    p_as.add_argument("--animation", default="")

    p_sim = sub.add_parser("simulation")
    sim_sub = p_sim.add_subparsers(dest="subcmd", required=True)
    p_sp = sim_sub.add_parser("play")
    p_sp.add_argument("--speed", type=float, default=1.0)
    sim_sub.add_parser("pause")
    sim_sub.add_parser("reset")

    p_shot = sub.add_parser("screenshot")
    p_shot.add_argument("path", nargs="?", default="")
    p_shot.add_argument("--transparent", action="store_true")

    p_tt = sub.add_parser("turntable")
    p_tt.add_argument("path", nargs="?", default="")
    p_tt.add_argument("--format", choices=["gif", "mp4", "sheet"], default="gif")
    p_tt.add_argument("--frames", type=int, default=72)
    p_tt.add_argument("--fps", type=int, default=24)
    p_tt.add_argument("--no-spin", action="store_true")
    p_tt.add_argument("--animate", action="store_true")

    p_spin = sub.add_parser("spin")
    p_spin.add_argument("--on", dest="enabled", action="store_true", default=None)
    p_spin.add_argument("--off", dest="enabled", action="store_false")
    p_spin.add_argument("--speed", choices=["slow", "normal", "fast"], default="")

    sub.add_parser("diagnostics")

    p_val = sub.add_parser("validate")
    p_val.add_argument("asset_id", nargs="?", default="")
    p_val.add_argument("--clean-project", action="store_true")

    p_exp = sub.add_parser("export")
    p_exp.add_argument("asset_id")
    p_exp.add_argument("path", nargs="?", default="")

    args = parser.parse_args()
    session = find_session(args.data_dir or None)
    base_url = args.url or session.get("base_url", "http://127.0.0.1:49152/api/v1")
    token = args.token or session.get("token", "")

    route = args.cmd
    payload: dict = {}

    if args.cmd == "import":
        payload = {"path": str(Path(args.path).resolve())}
    elif args.cmd == "bundle":
        payload = {"path": str(Path(args.scene_path).resolve()), "output": str(Path(args.output_zip).resolve()), "asset_id": args.asset_id}
    elif args.cmd == "list":
        payload = {"search": args.search, "category": args.category, "tag": args.tag}
    elif args.cmd == "inspect":
        payload = {"asset_id": args.asset_id}
    elif args.cmd == "trust":
        payload = {"asset_id": args.asset_id, "persistent": args.persistent, "allow_reload": True}
    elif args.cmd == "load":
        payload = {"asset_id": args.asset_id, "scene_path": args.scene, "trust": args.trust}
    elif args.cmd == "reload":
        payload = {"asset_id": args.asset_id}
    elif args.cmd == "camera":
        route = f"camera/{args.subcmd}"
        if args.subcmd == "set":
            if args.view:
                payload["view"] = args.view
            if args.yaw_deg is not None:
                payload["yaw_deg"] = args.yaw_deg
            if args.pitch_deg is not None:
                payload["pitch_deg"] = args.pitch_deg
            if args.distance is not None:
                payload["distance"] = args.distance
            if args.fov is not None:
                payload["fov"] = args.fov
            if args.ortho is not None:
                payload["orthographic"] = args.ortho == "true"
            if args.noclip is not None:
                payload["noclip"] = args.noclip == "true"
        elif args.subcmd == "frame":
            payload["node_path"] = args.node
        elif args.subcmd == "preset":
            payload["preset"] = args.preset
    elif args.cmd == "environment":
        route = f"environment/{args.subcmd}"
        if args.preset:
            payload["preset"] = args.preset
        if args.exposure is not None:
            payload["exposure"] = args.exposure
        if args.sun_energy is not None:
            payload["sun_energy"] = args.sun_energy
        if args.ambient_energy is not None:
            payload["ambient_energy"] = args.ambient_energy
        if args.grid is not None:
            payload["show_grid"] = args.grid == "true"
        if args.ground is not None:
            payload["show_ground"] = args.ground == "true"
        if args.wireframe is not None:
            payload["show_wireframe"] = args.wireframe == "true"
        if args.bbox is not None:
            payload["show_bbox"] = args.bbox == "true"
        if args.collision is not None:
            payload["show_collision"] = args.collision == "true"
        if args.chromatic_aberration is not None:
            payload["chromatic_aberration"] = args.chromatic_aberration
        if args.showroom:
            payload["showroom"] = args.showroom
    elif args.cmd == "showroom":
        if args.subcmd == "list":
            route = "showroom/list"
        elif args.subcmd == "set":
            route = "showroom/set"
            t = args.target
            if t.lower() in ("none", "studio", "plain", "warehouse", "holo", "trophy"):
                payload = {"showroom": t}
            else:
                payload = {"path": str(Path(t).resolve())}
        elif args.subcmd == "properties":
            route = "showroom/properties"
        elif args.subcmd == "set-property":
            route = "showroom/set_property"
            payload = {"name": args.name, "value": parse_value(args.value)}
        elif args.subcmd == "reset":
            route = "showroom/reset_properties"
    elif args.cmd == "property":
        route = f"property/{args.subcmd}"
        payload["node_path"] = args.node
        if args.subcmd in ("get", "set"):
            payload["name"] = args.name
        if args.subcmd == "set":
            payload["value"] = parse_value(args.value)
    elif args.cmd == "shader":
        route = f"shader/{args.subcmd}"
        if args.subcmd in ("get", "set"):
            payload["name"] = args.name
            if args.material:
                payload["material_id"] = args.material
        if args.subcmd == "set":
            payload["value"] = parse_value(args.value)
    elif args.cmd == "action":
        route = f"action/{args.subcmd}"
        if args.subcmd == "invoke":
            payload["method"] = args.method
            if args.args:
                payload["args"] = json.loads(args.args)
    elif args.cmd == "animation":
        route = f"animation/{args.subcmd}"
        if args.subcmd == "play":
            payload = {"animation": args.animation, "speed": args.speed}
        else:
            payload = {"time": args.time, "animation": args.animation}
    elif args.cmd == "simulation":
        route = f"simulation/{args.subcmd}"
        if args.subcmd == "play":
            payload = {"speed": args.speed}
    elif args.cmd == "screenshot":
        payload = {"path": str(Path(args.path).resolve()) if args.path else "", "transparent": args.transparent}
    elif args.cmd == "turntable":
        route = "capture/turntable"
        payload = {
            "path": str(Path(args.path).resolve()) if args.path else "",
            "format": args.format,
            "frames": args.frames,
            "fps": args.fps,
            "spin": not args.no_spin,
            "keep_motion": args.animate or args.no_spin,
        }
    elif args.cmd == "spin":
        route = "turntable/spin"
        if args.enabled is not None:
            payload["enabled"] = args.enabled
        if args.speed:
            payload["speed"] = args.speed
    elif args.cmd == "validate":
        payload = {"asset_id": args.asset_id, "clean_project": args.clean_project}
    elif args.cmd == "export":
        payload = {"asset_id": args.asset_id, "path": str(Path(args.path).resolve()) if args.path else ""}

    code, data = call_api(base_url, token, route, payload)
    print(json.dumps(data, indent=2))
    return 0 if (code == 200 and data.get("ok")) else 1


if __name__ == "__main__":
    sys.exit(main())

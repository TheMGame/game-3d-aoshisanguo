"""Project normalized model facts and construction layouts into the Multi03 client."""
import argparse
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HANDOFF = ROOT / "sanguo-three-kingdoms-research/handoff"
OUTPUT = ROOT / "client/data/mvp/multi03_buildings.json"
# At the city's 0° yaw and 30° pitch, diagonal walls project at the
# original sprites' slopes of +0.5 and -0.5.
CITY_YAW = 45
BUILDINGS = {
    "office": (7, "county_office"), "arch": (37, "recruitment_arch"),
    "house": (8, "house"), "house_alt": (217, "house_alt"),
    "barracks": (1, "sword_hall"), "spear_barracks": (2, "spear_hall"),
    "bow_barracks": (3, "bow_hall"), "market": (16, "market_square"),
    "farm": (35, "farm"), "workshop": (34, "workshop_yard"),
    "warehouse": (5, "warehouse"), "inn": (0, "inn"),
    "stable": (38, "stable"), "arsenal": (6, "arsenal"),
    "academy": (43, "academy"), "temple": (4, "temple"),
    "elite_barracks": (181, "elite_barracks"), "shipyard": (136, "shipyard"),
}
UNITS = {
    "worker": (17, "farmer_work_rig"), "swordsman": (20, "swordsman"),
    "archer": (21, "archer"), "spearman": (22, "spearman"),
    "axeman": (186, "axeman"), "gold_spearman": (238, "gold_spearman"),
    "crossbowman": (237, "crossbowman"),
}
# The six infantry meshes use the same human rig. Keep the scale of the
# incoming soldier until the three veteran sprite heights have been calibrated.
INFANTRY_SCALE = {186: 20, 238: 22, 237: 21}
GENERAL_ART = {23: "strategist", 24: "defender", 25: "mystic", 184: "warrior"}
RESOURCES = {"RES-09": "gold", "RES-00": "grain", "RES-04": "food", "RES-02": "wood", "RES-03": "iron"}


def read(path):
    return json.loads((HANDOFF / path).read_text(encoding="utf-8"))


def academy_catalog():
    # A fresh checkout does not include the local research handoff.
    table = read("data/technology.json")
    fields = ("ordinal", "group", "choices", "cost_base", "modifiers")
    families = [{key: row[key] for key in fields} for row in table["families"]]
    active = {choice for row in families for choice in row["choices"] if choice is not None}
    items = [{"id": item["id"], "name": item["name"]} for item in table["items"] if item["id"] in active]
    return {"items": items, "families": families}


def project():
    models = read("data/models.json")
    calibration = json.loads(Path(__file__).with_name("multi03_display_calibration.json").read_text(encoding="utf-8"))
    pixels_per_world_unit = calibration["viewport_height"] / calibration["orthographic_size"]
    layouts = {r["model"]: r["slots"] for r in read("data/construction-layouts.json")}
    table = (HANDOFF / "systems/building-model-index.md").read_text(encoding="utf-8")
    profiles = {}
    for row in models:
        model_id = row["id"]
        g = row["geometry"]
        profile = {
            "model_id": model_id, "label": row["name"], "class_index": row["class_index"],
            "hp": row["health_base_config"],
            "cost": {RESOURCES[e["resource"]]: e["amount"] for e in row["cost_entries"]},
            "geometry": g, "slots": layouts.get(model_id),
        }
        measured = calibration["models"].get(model_id)
        if measured:
            # Sprite bounds exclude transparent padding and dark shadows
            # (alpha >= 128 and at least one RGB channel >= 60).
            profile["sprite_reference_size"] = measured["source_pixels"]
            if "glb_pixels_at_base_scale" in measured:
                source_height = measured["source_pixels"][1] / calibration["source_pixels_per_cell"]
                mesh_height = measured["glb_pixels_at_base_scale"][1] / pixels_per_world_unit
                profile["display_scale"] = source_height / mesh_height
        profiles[model_id] = profile
    for veteran, recruit in INFANTRY_SCALE.items():
        profiles[f"MODEL-{veteran:03}"].setdefault("display_scale", profiles[f"MODEL-{recruit:03}"]["display_scale"])
    for model_id, rule_id in re.findall(r"\((MODEL-\d+)\)[^\n]*?\[([A-Z]+-R\d+)\]", table):
        rule = read(f"rules/{rule_id}.json")
        profiles[model_id]["manual"] = {"id": rule_id, "effect": rule["documented_effect"]}
    catalogs = {}
    for group, entries in (("buildings", BUILDINGS), ("units", UNITS)):
        catalogs[group] = {}
        for key, (index, asset) in entries.items():
            profile = profiles[f"MODEL-{index:03}"]
            record = {k: profile[k] for k in ("model_id", "label", "hp", "cost")}
            if "display_scale" in profile:
                record["display_scale"] = profile["display_scale"]
            if group == "buildings":
                g = profile["geometry"]
                record.update(asset=asset, footprint=[g["width"], g["height"]], yaw_degrees=CITY_YAW)
                # Fit actual vertices to the sprite height. A sprite's cast shadow can
                # add width, so using both dimensions would distort the model.
                record["city_height"] = profile["sprite_reference_size"][1] / calibration["source_pixels_per_cell"]
                # At 45 degrees, use one scale for the three reference image widths.
                # The tightest stage sets the limit so every mesh fits the footprint.
                if asset in calibration["construction_widths_cells"]:
                    record["stage_widths"] = calibration["construction_widths_cells"][asset]
                if key == "elite_barracks":
                    record["label"] = "精锐兵营"
            else:
                record.update(model=asset)
                profile["character_asset"] = asset
            catalogs[group][key] = record
    for index, asset in GENERAL_ART.items():
        profiles[f"MODEL-{index:03}"]["character_asset"] = asset
    # Civilian previews use the worker's scale. They do not enter the recruit roster.
    for index, asset in ((19, "merchant"), (178, "merchant_porter")):
        profiles[f"MODEL-{index:03}"].update(character_asset=asset, display_scale=profiles["MODEL-017"]["display_scale"])
    versions = {r["source_version_id"] for r in models}
    if versions != {calibration["source_version"]}:
        raise ValueError("Visual calibration and model versions differ")
    return {"source_version": versions.pop(), "profiles": profiles, **catalogs}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    for path, expected in [(OUTPUT, project()), (OUTPUT.with_name("academy_research.json"), academy_catalog())]:
        if args.check:
            if not path.exists() or expected != json.loads(path.read_text(encoding="utf-8")):
                raise SystemExit(f"{path.name} differs from handoff")
            print(f"{path.name} matches handoff")
        else:
            path.write_text(json.dumps(expected, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")

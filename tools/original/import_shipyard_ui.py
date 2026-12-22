"""Extract the supplied shipyard and disembark commands from ACT.LIB."""
from import_academy_ui import ROOT, SOURCE, Sprites, decode

ICONS = {"reed_ship": 8284, "tower_ship": 8285, "dock": 8286,
         "yard": 8288, "land": 8249, "land_all": 8250}

if __name__ == "__main__":
    dest = ROOT / "client/ui/assets/shipyard"
    dest.mkdir(parents=True, exist_ok=True)
    sprites = Sprites(SOURCE)
    for name, key in ICONS.items():
        decode(sprites, key).save(dest / f"{name}.png")

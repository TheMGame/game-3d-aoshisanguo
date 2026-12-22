"""Import horse commands and queue cards from the local game data."""
from import_academy_ui import ROOT, SOURCE, Sprites, decode

ICONS = {"breed": 8280, "train": 8281, "dismount": 8228, "unhitch": 8291,
         "horse": 30014, "warhorse": 30009, "rally": 8292}

if __name__ == "__main__":
    dest = ROOT / "client/ui/assets/stable"
    dest.mkdir(parents=True, exist_ok=True)
    sprites = Sprites(SOURCE)
    for name, key in ICONS.items():
        decode(sprites, key).save(dest / f"{name}.png")

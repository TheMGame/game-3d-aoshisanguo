"""Extract worker transport controls."""
from import_academy_ui import ROOT, SOURCE, Sprites, decode

ICONS = {"load": 8251, "once": 8254, "repeat": 8255, "title": 30001, "target": 30002}

if __name__ == "__main__":
    dest = ROOT / "client/ui/assets/logistics"
    dest.mkdir(parents=True, exist_ok=True)
    sprites = Sprites(SOURCE)
    for name, key in ICONS.items():
        decode(sprites, key).save(dest / f"{name}.png")

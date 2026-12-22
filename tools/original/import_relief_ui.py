"""Disaster relief controls at 53F2E2 and 53F356."""
from import_academy_ui import ROOT, SOURCE, Sprites, decode

if __name__ == "__main__":
    dest = ROOT / "client/ui/assets/relief"
    dest.mkdir(parents=True, exist_ok=True)
    sprites = Sprites(SOURCE)
    for name, key in (("confirm", 8383), ("cancel", 8385), ("coin", 8370)):
        decode(sprites, key).save(dest / f"{name}.png")

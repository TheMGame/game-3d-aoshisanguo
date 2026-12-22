"""Extract the supplied market actions and widgets (5B946F–5B9997)."""
from import_academy_ui import ROOT, SOURCE, Sprites, decode

ICONS = {"buy": 8217, "sell": 8216, "confirm": 8221, "cancel": 8222,
         "buying": 30003, "selling": 30004, "visitor": 30005,
         "price": 8131, "total": 8130, "plus": 8376, "minus": 8377}
for index, name in enumerate(("grain", "meat", "wood", "iron", "food", "wine")):
    ICONS[name] = 8420 + index

if __name__ == "__main__":
    dest = ROOT / "client/ui/assets/market"
    dest.mkdir(parents=True, exist_ok=True)
    sprites = Sprites(SOURCE)
    for name, key in ICONS.items():
        decode(sprites, key).save(dest / f"{name}.png")

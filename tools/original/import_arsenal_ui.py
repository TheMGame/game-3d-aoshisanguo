"""Extract workshop and vehicle buttons from the supplied ACT library."""
from import_academy_ui import ROOT, SOURCE, Sprites, decode

ICONS = {"supply_cart": 8258, "ladder": 8239, "thunder_cart": 8268,
         "catapult": 8241, "lantern_cart": 8257, "ballista": 8240,
         "kite_cart": 8242, "lantern": 8252, "kite": 8278,
         "camp": 8243, "pack": 8244, "leave": 8247, "leave_all": 8248}

if __name__ == "__main__":
    dest = ROOT / "client/ui/assets/arsenal"
    dest.mkdir(parents=True, exist_ok=True)
    sprites = Sprites(SOURCE)
    for name, key in ICONS.items():
        decode(sprites, key).save(dest / f"{name}.png")

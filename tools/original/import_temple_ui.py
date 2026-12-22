"""Import local ACT.LIB commands and the twelve offerings in 4655E0 order."""
from import_academy_ui import ROOT, SOURCE, Sprites, decode

DEST = ROOT / "client/ui/assets/temple"
ICONS = {"folk": 8282, "state": 8283, "revive": 8294,
         "meat": 8421, "wine": 8425, "incense": 8386,
         "level": 8361, "experience": 8362, "intelligence": 8357,
         "strength": 8358, "leadership": 8359, "loyalty": 8360,
         "roster": 302833, "officer": 30020}
RITES = [30270, 30273, 30281, 30280, 30272, 30275,
         30274, 30279, 30278, 30277, 30271, 30276]

if __name__ == "__main__":
    sprites = Sprites(SOURCE)
    DEST.mkdir(parents=True, exist_ok=True)
    for name, key in ICONS.items():
        decode(sprites, key).save(DEST / f"{name}.png")
    for index, key in enumerate(RITES):
        icon = decode(sprites, key)
        assert icon.size == (40, 40)
        icon.save(DEST / f"rite_{index}.png")

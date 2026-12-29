extends RefCounted
## Small unframed fittings for the parchment. Paint at 6x, cache at the HUD's mip levels.
const GLYPHS := {
	"等级": preload("res://ui/assets/opening/stat_level.png"),
	"经验": preload("res://ui/assets/temple/experience.png"),
	"攻击": preload("res://ui/assets/opening/stat_attack.png"),
	"体力": preload("res://ui/assets/opening/stat_health.png"),
	"士气": preload("res://ui/assets/temple/leadership.png"),
	"速度": preload("res://ui/assets/opening/stat_speed.png"),
	"智力": preload("res://ui/assets/temple/intelligence.png"),
	"武力": preload("res://ui/assets/temple/strength.png"),
	"统帅": preload("res://ui/assets/opening/stat_general.png"),
	"忠诚": preload("res://ui/assets/temple/loyalty.png"),
	"射程": preload("res://ui/assets/opening/stat_range.png"),
	"训练度": preload("res://ui/assets/opening/stat_guard.png"),
	"技能点": preload("res://ui/assets/academy/intellect.png"),
}
const METAL := """<svg xmlns="http://www.w3.org/2000/svg" width="108" height="108" viewBox="0 0 64 64">
<defs>
 <linearGradient id="gold" x2=".25" y2="1">
  <stop stop-color="#fff9bb"/><stop offset=".18" stop-color="#e49027"/><stop offset=".37" stop-color="#fff396"/>
  <stop offset=".65" stop-color="#b8600c"/><stop offset=".9" stop-color="#713004"/><stop offset="1" stop-color="#ffca49"/>
 </linearGradient>
 <linearGradient id="iron" x2=".8" y2=".5">
  <stop stop-color="#20202a"/><stop offset=".18" stop-color="#8997a9"/><stop offset=".38" stop-color="#fff"/>
  <stop offset=".59" stop-color="#a3acb9"/><stop offset=".91" stop-color="#393648"/><stop offset="1" stop-color="#63503b"/>
 </linearGradient>
 <radialGradient id="orb" cx=".32" cy=".26" r=".72">
  <stop stop-color="#fff"/><stop offset=".2" stop-color="#82e6ff"/><stop offset=".53" stop-color="#1a83e8"/>
  <stop offset=".86" stop-color="#122870"/><stop offset="1" stop-color="#4489b1"/>
 </radialGradient>
 <radialGradient id="wood" cx=".3" cy=".25" r=".73">
  <stop stop-color="#c74021"/><stop offset=".74" stop-color="#631612"/><stop offset="1" stop-color="#240d0d"/>
 </radialGradient>
</defs><g stroke="#2c1308" stroke-width="2.5" stroke-linejoin="round">%s</g></svg>"""
const FITTINGS := {
	"盾": """<circle cx="32" cy="33" r="29.5" fill="url(#gold)"/>
 <circle cx="32" cy="32" r="24" fill="url(#wood)"/>
 <path d="M13 19L51 45M13 45L51 19" stroke="#db9144" stroke-width="2"/>
 <path fill="url(#gold)" d="M32 5L40 24L59 32L40 40L32 59L24 40L5 32L24 24Z"/>
 <circle cx="32" cy="32" r="13" fill="url(#iron)"/>
 <circle cx="32" cy="32" r="7" fill="url(#gold)"/>
 <path d="M6 25Q11 6 30 5M27 27L31 25" fill="none" stroke="#fff8cd" stroke-width="2"/>""",
	"甲": """<path d="M18 4L32 11L46 4L55 14L48 36L56 57L33 61L8 57L16 36L9 14Z" fill="url(#iron)"/>
 <path d="M17 5L23 2Q32 12 41 2L47 6L32 23Z" fill="#b02d18"/>
 <path d="M19 4Q2 4 2 23L14 27L22 15Z M45 4Q62 4 62 23L50 27L42 15Z" fill="url(#gold)"/>
 <path d="M5 13L19 17M59 13L45 17M16 25Q32 31 48 25M15 32Q32 38 49 32M13 47Q32 53 51 47M11 53Q32 59 53 53M32 44V60" fill="none"/>
 <path d="M14 35Q32 40 50 35L52 44Q32 49 12 44Z" fill="#a6220f"/>
 <circle cx="32" cy="41" r="7" fill="url(#gold)"/>""",
	"法力": """<path d="M32 1L40 11L54 10L55 23L62 32L54 42L53 54L40 54L32 63L22 54L10 54L10 41L2 32L10 21L10 10L23 11Z" fill="url(#gold)"/>
 <circle cx="32" cy="32" r="24" fill="url(#gold)"/>
 <circle cx="32" cy="32" r="20" fill="url(#orb)"/>
 <path d="M17 31Q19 18 31 17" fill="none" stroke="white" stroke-width="3"/>
 <circle cx="24" cy="25" r="4" fill="white" stroke="none"/>""",
}
static var _cache := {}


static func texture(key: String) -> Texture2D:
	if GLYPHS.has(key):
		return GLYPHS[key]
	if not _cache.has(key):
		var image := Image.new()
		if image.load_svg_from_string(METAL % FITTINGS[key]) != OK:
			push_error("Unable to render " + key)
			return null
		image.generate_mipmaps()
		_cache[key] = ImageTexture.create_from_image(image)
	return _cache[key]

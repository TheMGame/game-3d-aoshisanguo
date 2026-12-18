extends Control
## Shared recruitment display for tick-based and timed matches.

const ARCH := preload("res://ui/assets/portraits/arch.png")
const WORKER := preload("res://ui/assets/portraits/worker.png")
const HOUSE := preload("res://ui/assets/hud/city.png")
const INK := Color("#472918")
const CARD_SHADER := preload("res://ui/rts/recruit_card.gdshader")

var cards: Array[TextureRect] = []
var count := 0
var population := ""
var status := ""


func _ready() -> void:
	custom_minimum_size = Vector2(190, 100)
	size_flags_vertical = SIZE_EXPAND_FILL
	var waiting := ShaderMaterial.new()
	waiting.shader = CARD_SHADER
	for i in 10:
		var card := TextureRect.new()
		card.texture = WORKER
		card.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		card.material = waiting.duplicate() if i == 0 else waiting
		card.mouse_filter = MOUSE_FILTER_IGNORE
		card.hide()
		add_child(card)
		cards.append(card)
	resized.connect(_layout)


func refresh(game: RtsMatch, arch: RtsStructure) -> void:
	var used := game.worker_count()
	var limit := game.population_limit()
	var next_population := "%d/%d" % [used, limit]
	var next_status := "可招募民夫"
	var progress := 0.0
	if not arch.queue.is_empty():
		var job := arch.queue[0]
		(cards[0].material as ShaderMaterial).set_shader_parameter("looping", arch.repeat_recruit)
		(cards[1].material as ShaderMaterial).set_shader_parameter("looping", arch.repeat_recruit)
		if job.has("progress"):
			progress = float(job.progress) / 250.0
		else:
			progress = 1.0 - float(job.remaining) / float(game.config.worker_seconds)
		if used >= limit:
			next_status = "等待民居"
		elif not job.started:
			next_status = "等待招募" if game.can_pay(arch.map_index, game.config.units.worker.cost) else "等待木材和谷物"
		else:
			next_status = "招募中  %d%%" % floori(progress * 100.0)
		if arch.repeat_recruit:
			next_status = "无限招募 · " + next_status
		(cards[0].material as ShaderMaterial).set_shader_parameter("progress", progress)
	if count != arch.queue.size() or population != next_population or status != next_status:
		count = arch.queue.size()
		population = next_population
		status = next_status
		_layout()


func _layout() -> void:
	var available := size.x - 86.0
	var columns := clampi(int(available / 40), 5, 10)
	var rows := 2 if count > columns else 1
	var edge := floorf(minf((size.y - 30) / rows, available / maxi(5, mini(count, columns)))) - 5
	for i in cards.size():
		cards[i].visible = i < count
		cards[i].size = Vector2.ONE * edge
		cards[i].position = Vector2(84, 30) + Vector2(i % columns, i / columns) * (edge + 5)
	queue_redraw()


func _draw() -> void:
	var portrait := Rect2(3, 1, (minf(size.y, 112) - 4) * 0.65, size.y - 4)
	draw_rect(portrait.grow(2), INK)
	draw_texture_rect(ARCH, portrait, false)
	draw_texture_rect(HOUSE, Rect2(83, 0, 25, 24), false)
	var font := get_theme_default_font()
	draw_string(font, Vector2(111, 19), population, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, INK)
	draw_string(font, Vector2(164, 18), status, HORIZONTAL_ALIGNMENT_LEFT, size.x - 164, 14, INK)
	for i in count:
		var rect := cards[i].get_rect()
		draw_rect(Rect2(rect.position + Vector2(2, 2), rect.size).grow(1), Color("#3a271d"))
		draw_rect(rect.grow(1), Color("#fff0ab") if i == 0 else Color("#76583a"))

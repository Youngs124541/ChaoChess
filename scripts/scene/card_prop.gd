class_name CardProp
extends Node3D
## Physical leaf pivoted around its centre during the glove reveal.
var kind := -1

static func make(p_kind: int) -> CardProp:
	var card := CardProp.new()
	card.name = "ShownCard"
	card.kind = p_kind
	card.add_child(model_for(p_kind))
	var rarity := ChaosGame.rarity_of(p_kind)
	var style := CardFace.style_of(rarity)
	card.caption(ChaosGame.RARITY_NAMES[rarity], 0.54, 24, 0.0018, style.ink)
	card.caption(ChaosGame.CARD_NAMES[p_kind], 0.412, 36, 0.00205, style.ink)
	card.caption(ChaosGame.CARD_TEXT[p_kind], -0.29, 23, 0.0017, style.ink, 455)
	return card

static func model_for(p_kind: int) -> Node3D:
	var slug := str(ChaosGame.Card.find_key(p_kind)).to_lower()
	var scene: PackedScene = load("res://assets/card_models/%s.scn" % slug)
	return scene.instantiate()

func caption(value: String, y: float, font_size: int, unit: float, color: Color, width := 0) -> void:
	var label := Label3D.new()
	label.text = value
	label.position = Vector3(0, y, 0.031)
	label.font_size = font_size
	label.pixel_size = unit
	label.modulate = color
	label.outline_size = 0
	label.double_sided = false
	if width > 0:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.width = width
	add_child(label)

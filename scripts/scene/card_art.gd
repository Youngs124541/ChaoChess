class_name CardArt
extends Control
## A baked portrait in the fan and a live mesh during inspection.
var kind := -1
var mini := false
var dim := false
var portrait: Texture2D

func _ready() -> void:
	var slug := "back" if kind < 0 else str(ChaosGame.Card.find_key(kind)).to_lower()
	portrait = load("res://assets/card_portraits/%s.png" % slug)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func _draw() -> void:
	if portrait == null:
		return
	var parent := get_parent() as Control
	draw_texture_rect(portrait, Rect2(-position, parent.size), false, Color("c5c1bb") if dim else Color.WHITE)
	if dim and mini:
		var center := parent.size * Vector2(0.5, 0.18) - position
		draw_circle(center, 7.0, Color("352a32"))
		draw_arc(center + Vector2(0, -1), 2.8, PI, TAU, 12, Color.WHEAT, 1.4, true)
		draw_rect(Rect2(center + Vector2(-4, -1), Vector2(8, 5)), Color.WHEAT)


func inspect() -> void:
	var studio := CardStudio.make(self)
	var page := CardProp.model_for(kind)
	studio.add_child(page)
	portrait = studio.get_texture()
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	queue_redraw()
	page.rotation_degrees = Vector3(5, -24, 1)
	var turn := create_tween()
	turn.tween_property(page, "rotation_degrees", Vector3(3, -5, 0), 0.46).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	turn.tween_callback(studio.set.bind("render_target_update_mode", SubViewport.UPDATE_ONCE))

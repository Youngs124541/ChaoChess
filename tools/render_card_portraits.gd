extends SceneTree
## godot --path . -s tools/render_card_portraits.gd [-- BARRIER]
func _initialize() -> void:
	render.call_deferred()

func render() -> void:
	var viewport := CardStudio.make(root)
	var names := ChaosGame.Card.keys()
	names.append("BACK")
	for id: String in names:
		if not OS.get_cmdline_user_args().is_empty() and id not in OS.get_cmdline_user_args():
			continue
		var page := ChaosPage.make(ChaosGame.Card.BARRIER if id == "BACK" else ChaosGame.Card[id])
		if id != "BACK" and save_model(page, id.to_lower()) != OK:
			quit(1)
			return
		page.rotation_degrees = Vector3(3, 175 if id == "BACK" else -5, 0)
		viewport.add_child(page)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var path := "res://assets/card_portraits/%s.png" % id.to_lower()
		var result := viewport.get_texture().get_image().save_png(path)
		if result != OK:
			push_error(error_string(result))
			quit(1)
			return
		page.free()
	quit()


## Pack the same meshes for runtime so the reveal never rebuilds swept geometry.
func save_model(page: ChaosPage, slug: String) -> Error:
	var model := Node3D.new()
	model.name = slug.to_pascal_case()
	for part: MeshInstance3D in page.get_children():
		var copy := MeshInstance3D.new()
		copy.name = part.name
		copy.mesh = part.mesh
		model.add_child(copy)
		copy.owner = model
	var packed := PackedScene.new()
	var result := packed.pack(model)
	if result == OK:
		result = ResourceSaver.save(packed, "res://assets/card_models/%s.scn" % slug, ResourceSaver.FLAG_COMPRESS)
	model.free()
	return result

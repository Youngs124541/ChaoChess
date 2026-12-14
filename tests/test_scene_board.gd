extends "res://tests/test_scene.gd"
## Корпус доски из деталей Blender: планки и углы подстраиваются под ширину
## 6, 8 и 10, знак архива стоит на передней планке, половины «Раскола поля»
## уходят вместе со своими клетками, планками и торцами, а клетка под каждой
## плиткой совпадает с выбором клетки в обеих ориентациях.


func run_async(p_tree: SceneTree) -> void:
	tree = p_tree
	for w in [6, 8, 10]:
		for black in [false, true]:
			await test_board(w, black)
	await test_table_clearance()


func _bounds(parent: Node3D, pattern := "*") -> AABB:
	var bounds := AABB()
	for mesh: MeshInstance3D in parent.find_children(pattern, "MeshInstance3D", true, false):
		# Мягкое свечение — прозрачный билборд, у него нет физической границы.
		if mesh.mesh is QuadMesh:
			continue
		var part := mesh.global_transform * mesh.get_aabb()
		bounds = part if bounds == AABB() else bounds.merge(part)
	return bounds


func test_table_clearance() -> void:
	var room := ArchiveRoom.new()
	var board := BoardView.new()
	tree.root.add_child(room)
	tree.root.add_child(board)
	for width in [6, 8, 10]:
		board.build(width, 8, _letters(width))
		room.deck.fit_beside_board(width)
		var deck := _bounds(room.deck)
		var tray := _bounds(room.trays[0])
		check(deck.position.z - tray.end.z > 0.1, "%d files: clear gap between deck and tray" % width)
		for gap in [0.0, BoardView.RIFT_GAP]:
			board.set_rift_gap(gap)
			var frame := _bounds(board, "Rail*").merge(_bounds(board, "Corner*"))
			var tag := "%d files, gap %.2f: " % [width, gap]
			check(frame.position.x - deck.end.x > 0.1, tag + "deck clear of frame")
			check(frame.position.x - tray.end.x > 0.1, tag + "tray clear of frame")
			check(_bounds(room.get_node("DeskLamp")).end.x < frame.position.x, tag + "lamp outside frame")
			check(_bounds(room.get_node("SeaChart")).position.x > frame.end.x, tag + "chart outside frame")
			if width == 10 and gap > 0:
				print("  10x8 deck to frame %.3f, deck to tray %.3f, tray to frame %.3f" % [
					frame.position.x - deck.end.x, deck.position.z - tray.end.z, frame.position.x - tray.end.x])
	board.queue_free()
	room.queue_free()
	await frames(1)


func _letters(w: int) -> PackedStringArray:
	var out: PackedStringArray = []
	var shift := (w - 8) / 2
	for x in w:
		out.append("z" if x - shift < 0 else ("i" if x - shift > 7 else char(97 + x - shift)))
	return out


func test_board(w: int, black: bool) -> void:
	var b := BoardView.new()
	b.view_from_black = black
	tree.root.add_child(b)
	b.build(w, 8, _letters(w))
	await frames(1)
	var tag := "%d×8%s" % [w, " (чёрные)" if black else ""]
	var count := func(prefix: String) -> int:
		var n := 0
		for c in b.get_children():
			if String(c.name).begins_with(prefix):
				n += 1
		return n
	check(count.call("RailNear") == w and count.call("RailFar") == w, tag + ": a rail segment per file on the near and far sides")
	check(count.call("RailLeft") == 8 and count.call("RailRight") == 8, tag + ": a rail segment per rank on both sides")
	check(count.call("Corner") == 4 and count.call("Tile") == w * 8, tag + ": four corners and a tile per square")
	var all_meshes := true
	for c in b.get_children():
		if (String(c.name).begins_with("Rail") or String(c.name).begins_with("Tile") or String(c.name).begins_with("Corner")) and (c as MeshInstance3D).mesh == null:
			all_meshes = false
	check(all_meshes, tag + ": every part has a mesh from the board kit")
	# Углы — на углах поля, знак — в центре передней планки (к камере).
	var corners_ok := true
	for i in 4:
		var p: Vector3 = b.get_node("Corner%d" % i).position
		corners_ok = corners_ok and is_equal_approx(absf(p.x), w / 2.0) and is_equal_approx(absf(p.z), 4.0)
	check(corners_ok, tag + ": corners follow the board width")
	var emblem: Node3D = b.get_node("Emblem")
	check(is_zero_approx(emblem.position.x) and emblem.position.z > 4.0, tag + ": archive sign sits on the front rail")
	check(_tiles_match(b), tag + ": every tile is picked as its own square")
	# Раскол: торцы скрыты, пока доска целая.
	var rift_part: Node3D = b.get_node("RiftFaceW0")
	check(not rift_part.visible and not b.get_node("RailEndBL").visible, tag + ": rift faces hidden on a whole board")
	var left_far: Node3D = b.get_node("RailLeft7")
	var left_near: Node3D = b.get_node("RailLeft0")
	var d_far: float = left_far.position.z - b.square_to_world(Vector2i(0, 7)).z
	var d_near: float = left_near.position.z - b.square_to_world(Vector2i(0, 0)).z
	var face_w: float = rift_part.position.z - b.square_to_world(Vector2i(0, ChessGame.RIFT_RANK - 1)).z
	var face_b: float = (b.get_node("RiftFaceB0") as Node3D).position.z - b.square_to_world(Vector2i(0, ChessGame.RIFT_RANK)).z
	b.set_rift_gap(BoardView.RIFT_GAP)
	check(rift_part.visible and b.get_node("RailEndBL").visible and b.get_node("RailEndWR").visible, tag + ": open rift shows layered faces and rail ends")
	check(is_equal_approx(left_far.position.z - b.square_to_world(Vector2i(0, 7)).z, d_far)
		and is_equal_approx(left_near.position.z - b.square_to_world(Vector2i(0, 0)).z, d_near), tag + ": side rails move with their half")
	check(is_equal_approx(rift_part.position.z - b.square_to_world(Vector2i(0, ChessGame.RIFT_RANK - 1)).z, face_w)
		and is_equal_approx((b.get_node("RiftFaceB0") as Node3D).position.z - b.square_to_world(Vector2i(0, ChessGame.RIFT_RANK)).z, face_b), tag + ": rift faces move with their half")
	# Торцы смотрят в щель: лицо (-X модели) направлено от своей половины.
	var faces_gap := true
	for n in ["RailEndWL", "RailEndWR", "RailEndBL", "RailEndBR"]:
		var cap: Node3D = b.get_node(n)
		var white_half: bool = (n as String).begins_with("RailEndW")
		var own_z: float = b.square_to_world(Vector2i(0, ChessGame.RIFT_RANK - 1 if white_half else ChessGame.RIFT_RANK)).z
		var face_dir: Vector3 = cap.basis * Vector3(-1, 0, 0)
		faces_gap = faces_gap and signf(face_dir.z) == signf(cap.position.z - own_z)
	check(faces_gap, tag + ": rail ends face into the gap")
	check(_tiles_match(b), tag + ": tiles still match picking with the rift open")
	b.set_rift_gap(0.0)
	check(not rift_part.visible, tag + ": closing the rift hides the faces")
	b.queue_free()
	await frames(1)


func _tiles_match(b: BoardView) -> bool:
	for x in b.files:
		for y in b.ranks:
			var t: Node3D = b.get_node("Tile%d_%d" % [x, y])
			if b.world_to_square(t.position) != Vector2i(x, y) or not t.position.is_equal_approx(b.square_to_world(Vector2i(x, y))):
				return false
	return true

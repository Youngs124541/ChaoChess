extends "res://tests/test_scene.gd"
## Детальные модели предметов: каталог и сцены, точки хвата и действия,
## удар «Молотка» гранью по верху цели, чаша «Пепельницы» как место
## сжигания, раздельные дужки «Наручников» на запястьях перчаток, поднос.

const HAMMER := ChaosGame.Item.HAMMER
const ASHTRAY := ChaosGame.Item.ASHTRAY
const CUFFS := ChaosGame.Item.CUFFS


func run_async(p_tree: SceneTree) -> void:
	tree = p_tree
	main = load("res://scenes/main.tscn").instantiate()
	main.initial_mode = ChaosMatch.Mode.TWO_PLAYERS
	tree.root.add_child(main)
	await frames(3)
	test_catalog_scenes()
	test_glove_model_joints()
	await test_glove_hammer_lands_on_target()
	await test_free_hammer_lands_on_target()
	await test_ashtray_burns_in_bowl()
	await test_cuffs_hinges_and_wrists()
	await test_tray_models()
	main.queue_free()
	await frames(2)


func test_catalog_scenes() -> void:
	for kind in ChaosGame.ITEM_KINDS:
		check(ItemCatalog.has_model(kind), "item %d has a model scene" % kind)
		var m := ItemCatalog.instantiate(kind)
		check(m.has_marker("Grip"), "item %d has a grip point" % kind)
		check(m.find_children("*", "MeshInstance3D", true, false).size() > 0, "item %d has meshes" % kind)
		m.free()
	var hm := ItemCatalog.instantiate(HAMMER)
	check(hm.has_marker("Strike"), "hammer has strike point")
	hm.free()
	var am := ItemCatalog.instantiate(ASHTRAY)
	check(am.has_marker("BowlCenter") and am.has_marker("GripRight"), "ashtray has bowl and right-hand grip")
	am.free()
	# Вид без модели получает заглушку с хватом, игра не падает.
	var ph := ItemCatalog.instantiate(15)
	check(ph != null and ph.has_marker("Grip"), "future item gets a placeholder with grip")
	ph.free()


## Перчатки из Blender: три пальца по три фаланги и большой палец; кулак
## смыкается вокруг точки хвата, правая — зеркало левой.
func test_glove_model_joints() -> void:
	for glove in [main.glove_left, main.glove_right]:
		glove.idle = false
		var tips: Array[Node3D] = []
		for i in 3:
			for k in 3:
				check(glove.find_child("Finger%d_%d" % [i, k + 1], true, false) != null, "glove finger %d joint %d" % [i, k + 1])
			tips.append(glove.find_child("Finger%d_3M" % i, true, false))
		check(glove.find_child("Thumb_2", true, false) != null, "glove has a jointed thumb")
		var hold: Vector3 = glove.to_global(glove.hold_transform().origin)
		glove.set_grip(0.0)
		var open_d := 0.0
		for t in tips:
			open_d += t.global_position.distance_to(hold) / 3.0
		glove.set_grip(1.0)
		var fist_d := 0.0
		for t in tips:
			fist_d += t.global_position.distance_to(hold) / 3.0
		check(fist_d < open_d - 0.1 and fist_d < 0.3, "fist closes around the hold point (%.2f → %.2f)" % [open_d, fist_d])
		glove.set_grip(0.0)
		glove.idle = true
	var lx: float = main.glove_left.to_local(main.glove_left.find_child("Thumb_1", true, false).global_position).x
	var rx: float = main.glove_right.to_local(main.glove_right.find_child("Thumb_1", true, false).global_position).x
	check(lx > 0.1 and rx < -0.1, "thumbs face the middle of the table on both gloves")


func test_glove_hammer_lands_on_target() -> void:
	main.load_test_position(0)
	await frames(2)
	for glove in [main.glove_left, main.glove_right]:
		var target := sq("f1")
		var contact: Vector3 = main._hammer_contact(target)
		glove.idle = false
		main._spawn_item_prop(HAMMER, glove)
		var side := 1.0 if glove.is_left else -1.0
		var hs := float(ItemCatalog.entry(HAMMER)["hold_scale"])
		var strike_local: Vector3 = glove.hold_transform() * (ItemProp.held_marker(HAMMER, "Strike", not glove.is_left) * hs)
		var at: Vector3 = contact - strike_local
		main._swing_glove(1.0, glove, at, at, side)
		var hit: Vector3 = main.item_prop.global_marker("Strike")
		check(hit.distance_to(contact) < 0.03, "glove hammer face lands on target top (%.3f)" % hit.distance_to(contact))
		check(main.item_prop.get_parent() == glove, "hammer held by the glove")
		main._swing_glove(0.0, glove, at, at, side)
		var raised: Vector3 = main.item_prop.global_marker("Strike")
		check(raised.y > contact.y + 0.5, "raised hammer head is well above the target")
		# Боёк смотрит вниз в момент удара: грань ниже рукояти.
		main._swing_glove(1.0, glove, at, at, side)
		var grip: Vector3 = main.item_prop.global_position
		check(hit.y < grip.y + 0.05, "strike face points down at impact")
		main._drop_item_prop()
		glove.idle = true


func test_free_hammer_lands_on_target() -> void:
	var target := sq("e2")
	var contact: Vector3 = main._hammer_contact(target)
	main._spawn_item_prop(HAMMER, null)
	var s: float = main.FREE_HAMMER_SCALE
	var origin: Vector3 = main._free_strike_origin(target, s)
	main._swing_free(1.0, origin, s)
	check(main.item_prop.global_marker("Strike").distance_to(contact) < 0.03, "player's hammer face lands on target top")
	main._drop_item_prop()
	main.hammer_target = target
	main._place_aim_prop()
	check(main.aim_prop != null and main.aim_prop.global_marker("Strike").y > contact.y + 0.4, "aim hammer is raised over the target")
	main._remove_aim_prop()
	main.hammer_target = ChessMove.NO_SQUARE


func test_ashtray_burns_in_bowl() -> void:
	for glove in [null, main.glove_right]:
		main._spawn_item_prop(ASHTRAY, glove)
		await frames(2)
		main._start_card_burn()
		var fx: ItemFx = null
		for c in main.item_prop.get_children():
			if c is ItemFx:
				fx = c
		check(fx != null and fx.is_burning(), "card burn starts in the ashtray")
		if fx != null:
			var bowl: Vector3 = main.item_prop.global_marker("BowlCenter")
			check(fx.global_position.distance_to(bowl) < 0.01, "burn sits on the bowl floor")
			# Чаша смотрит вверх: «вверх» эффекта близок к мировому.
			check(fx.global_transform.basis.y.normalized().dot(Vector3.UP) > 0.6, "bowl opening faces up")
		var guard := 0
		while fx != null and is_instance_valid(fx) and guard < 600:
			await tree.process_frame
			guard += 1
		check(fx == null or not is_instance_valid(fx), "burn effect removes itself")
		main._drop_item_prop()


func test_cuffs_hinges_and_wrists() -> void:
	var p := ItemProp.make(CUFFS)
	main.add_child(p)
	await frames(1)
	check(p.model.hinge_count() == 2, "two separate cuff jaws can swing")
	var jaw := p.model.find_child("CuffL_Jaw", true, false) as MeshInstance3D
	var closed := jaw.global_transform * jaw.get_aabb().get_center()
	p.set_open(1.0)
	check((jaw.global_transform * jaw.get_aabb().get_center()).distance_to(closed) > 0.1, "open jaw swings away from the lock")
	p.set_open(0.0)
	check((jaw.global_transform * jaw.get_aabb().get_center()).distance_to(closed) < 0.001, "closed jaw returns to the lock")
	p.queue_free()
	main._lock_glove_chain(true, true)
	await frames(30)
	for g in [main.glove_left, main.glove_right]:
		check(g.is_cuffed(), "glove wrist cuffed")
		var cuff: ItemProp = g.get_node("Shackle")
		var ring: Vector3 = cuff.global_marker("CuffWristL")
		var wrist: Vector3 = g.to_global(g.wrist_transform().origin)
		check(ring.distance_to(wrist) < 0.02, "cuff ring centred on the glove wrist")
		check(not (cuff.model.find_child("CuffR", true, false) as Node3D).visible, "only one cuff per wrist")
	check(main.glove_chain != null and main.glove_chain.get_child_count() > 10, "chain between the gloves")
	var first: Vector3 = main.glove_chain.get_child(0).global_position
	check(first.distance_to(main.glove_left.wrist_position()) < 0.5, "chain starts at the left cuff eye")
	main._lock_glove_chain(false)
	check(not main.glove_left.is_cuffed() and main.glove_chain == null, "chain removed")


func test_tray_models() -> void:
	main.load_test_position(0)
	await frames(2)
	for tray in main.archive.trays:
		var props: Array = tray.find_children("*", "", true, false).filter(func(n): return n is ItemProp)
		var kinds := {}
		for p in props:
			kinds[(p as ItemProp).kind] = true
			# Предмет лежит на подносе, а не висит и не тонет.
			var box: AABB = (p as ItemProp).model.mesh_aabb(tray)
			check(box.position.y > -0.05 and box.position.y < 0.15, "tray item rests on the tray (%.2f)" % box.position.y)
		check(kinds.has(HAMMER) and kinds.has(ASHTRAY), "tray shows hammer and ashtray models")
		check(props.size() == 4 and tray.get_node("Nests").get_children().filter(func(n): return String(n.name).begins_with("Nest")).size() == 4, "four nests, one copy in each")
		var zs := {}
		for p in props:
			zs[snappedf((p as ItemProp).position.z, 0.01)] = true
		check(zs.size() == props.size(), "every copy lies in its own nest")
	# Израсходованная копия оставляет пустое гнездо, остальные не сдвигаются.
	var tray: ItemTray = main.archive.trays[0]
	var before := {}
	for p in tray.find_children("Slot*", "", true, false):
		before[String(p.name)] = (p as Node3D).position
	tray.set_stock([HAMMER, ASHTRAY], [1, 2], true)
	var after := tray.find_children("Slot*", "", true, false).filter(func(n): return not n.is_queued_for_deletion())
	check(after.size() == 3, "used copy leaves its nest empty")
	var kept := true
	for p in after:
		if not before.has(String(p.name)) or before[String(p.name)].distance_to((p as Node3D).position) > 0.001:
			kept = false
	check(kept, "remaining copies stay in their nests")

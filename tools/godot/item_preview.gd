extends SceneTree
## Кадр предмета крупным планом (проверка модели и материалов вне игры).
##   godot --path . -s res://tools/godot/item_preview.gd -- --scene=res://assets/items/hammer.glb --out=/tmp/h.png [--yaw=30 --pitch=-20 --dist=2.2]

func _initialize() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var root3d := Node3D.new()
	get_root().add_child(root3d)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	# Как в main.tscn: тёмный фон, слабый холодный эмбиент, filmic.
	e.background_color = Color(0.015, 0.025, 0.035)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.32, 0.42, 0.5)
	e.ambient_light_energy = 0.26
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_white = 1.4
	e.glow_enabled = true
	e.glow_intensity = 0.55
	e.glow_bloom = 0.06
	env.environment = e
	root3d.add_child(env)
	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.85, 0.65)
	key.light_energy = 1.4
	key.rotation_degrees = Vector3(-45, 35, 0)
	root3d.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.5, 0.6, 1.0)
	fill.light_energy = 0.5
	fill.rotation_degrees = Vector3(-20, -140, 0)
	root3d.add_child(fill)
	var item: Node3D
	if args.has("glove"):
		# Перчатка с предметом в хвате: --glove=left|right --kind=N [--roll=рад --cuffed]
		var g := Glove.new()
		g.is_left = args["glove"] == "left"
		g.idle = false
		root3d.add_child(g)
		await process_frame
		g.rotation = Vector3(float(args.get("pitch_glove", "0")), float(args.get("yaw_glove", "0")), float(args.get("roll", "0")))
		if args.has("kind"):
			var k := int(args["kind"])
			var p := ItemProp.make_held(k, not g.is_left)
			p.transform = g.hold_transform() * Transform3D(Basis.from_scale(Vector3.ONE * float(ItemCatalog.entry(k)["hold_scale"])), Vector3.ZERO)
			g.add_child(p)
			g.set_pose(Glove.Pose.FIST if k == ChaosGame.Item.HAMMER else Glove.Pose.SHOW)
		if args.has("cuffed"):
			g.set_cuffed(true)
		if args.has("piece"):
			# Хват фигуры: --piece=1..6 (фигура в начале координат).
			var pt := int(args["piece"])
			var pc := PieceFactory.create(pt)
			root3d.add_child(pc)
			g.transform = g.grip_transform(pt)
			g.set_grip(float(args.get("curl", str(g.grip_curl(pt)))))
		if args.has("pose"):
			g.set_pose(int(args["pose"]))
		if args.has("grip"):
			g.set_grip(float(args["grip"]))
		if args.has("dbg"):
			# Отладка материалов: --dbg=nonormal|noorm|albedo
			for mi in g.find_children("*", "MeshInstance3D", true, false):
				for si in (mi as MeshInstance3D).get_surface_override_material_count():
					var mat := (mi as MeshInstance3D).get_active_material(si)
					if mat is StandardMaterial3D:
						var sm3 := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
						if args["dbg"] == "nonormal":
							sm3.normal_enabled = false
						elif args["dbg"] == "noorm":
							sm3.ao_enabled = false
							sm3.metallic_texture = null
							sm3.roughness_texture = null
							sm3.metallic = 0.0
							sm3.roughness = 0.8
						(mi as MeshInstance3D).set_surface_override_material(si, sm3)
		if args.has("mark"):
			# Отметка точки щепоти (проверка позы PINCH).
			var m := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.03
			sm.height = 0.06
			m.mesh = sm
			g.add_child(m)
			m.position = g.pinch_point()
		item = g
	elif args.has("board"):
		# Доска без партии: --board=6|8|10 [--rift] [--cam=x,y,z --look=x,y,z]
		var bv := BoardView.new()
		root3d.add_child(bv)
		var w := int(args["board"])
		var letters: PackedStringArray = []
		for x in w:
			letters.append(char(97 + x - (w - 8) / 2) if x - (w - 8) / 2 >= 0 else "z")
		bv.build(w, 8, letters)
		if args.has("rift"):
			bv.set_rift_gap(BoardView.RIFT_GAP)
		item = bv
		await process_frame
	elif args.has("kind"):
		var ip := ItemProp.make(int(args["kind"]))
		root3d.add_child(ip)
		await process_frame
		ip.set_open(float(args.get("open", "0")))
		item = ip
	else:
		var res = load(args.get("scene", "res://assets/items/hammer.glb"))
		if res == null:
			push_error("no scene")
			quit(1)
			return
		item = res.instantiate()
		await process_frame
	var aabb := AABB()
	var first := true
	for mi in item.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
		aabb = b if first else aabb.merge(b)
		first = false
	var center := aabb.get_center()
	var dist := float(args.get("dist", str(aabb.size.length() * 1.3)))
	var cam := Camera3D.new()
	cam.fov = 40
	root3d.add_child(cam)
	var dir := Basis.from_euler(Vector3(deg_to_rad(float(args.get("pitch", "-25"))), deg_to_rad(float(args.get("yaw", "30"))), 0)) * Vector3(0, 0, 1)
	cam.look_at_from_position(center + dir * dist, center)
	if args.has("cam"):
		var c := (args["cam"] as String).split_floats(",")
		var l := (args.get("look", "0,0,0") as String).split_floats(",")
		cam.look_at_from_position(Vector3(c[0], c[1], c[2]), Vector3(l[0], l[1], l[2]))
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(args.get("out", "/tmp/item.png"))
	print("saved ", args.get("out"))
	quit()

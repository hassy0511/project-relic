extends RefCounted
## 仕掛けの見た目（GadgetView・content/gadgets.json。42 章 3.1、43 章 9 章）のテスト：
## 遺構の足場・扉・スイッチ・壊せる物のすべてに部品がある、天板の上の面と輪郭が当たり判定と同じ、見た目が状態に従う（入ったときにもう済んでいる物も）

const TYPES := ["mover", "door", "switch", "breakable"]

var h: TestHelpers


func _init(helpers: TestHelpers) -> void:
	h = helpers


func _rooms(area: String) -> Dictionary:
	var d: Dictionary = U.load_json("res://content/areas/%s.json" % area)
	return d.rooms


func _game(room: String, flags: Array, spawn := "") -> GameSim:
	var g := GameSim.new()
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.size = Vector2i(2, 2)
	h.tree.root.add_child(vp)
	vp.add_child(g)
	g.setup({"world": World.load_manifest("res://content/world.json"), "tuning": TestHelpers.default_tuning(), "seed": 1})
	g.god_mode = true
	for f in flags:
		g.set_flag(f)
	g.load_room(room, spawn)
	return g


func _view(g: GameSim) -> GadgetView:
	var v := GadgetView.new()
	g.get_parent().add_child(v)
	v.build(g)
	return v


func _by_id(list: Array, id: String):
	for o in list:
		if o.id == id:
			return o
	return null


func _verts(part: String, kit: Dictionary) -> PackedVector3Array:
	var out := PackedVector3Array()
	var m := RoomKit.part_mesh(part, kit)
	for s in m.get_surface_count():
		out.append_array(m.surface_get_arrays(s)[Mesh.ARRAY_VERTEX])
	return out


## 遺構の 1 章の仕掛けは、どれも部品で描かれる（箱のまま残らない）。形の名前・部品の書き間違いも無い
func test_gadgets_all_ruins_props_have_parts() -> void:
	var table := GadgetView.looks()
	var count := 0
	var bad: Array = []
	var rooms := _rooms("ch1_ruins")
	for r in rooms:
		var kit := RoomKit.load_kit(String(rooms[r].get("kit", "")))
		for p in rooms[r].get("props", []):
			if not String(p.type) in TYPES:
				continue
			count += 1
			var n := GadgetView.look_name(p, kit, table)
			if n == "":
				bad.append("%s：形が無い" % p.id)
				continue
			var look: Dictionary = table[n]
			if look.type != p.type:
				bad.append("%s：種類が違う形 %s" % [p.id, n])
			if look.has("size") and not RoomGeo.v3(look.size).is_equal_approx(RoomGeo.v3(p.size)):
				bad.append("%s：大きさの違う形 %s" % [p.id, n])
			for part in GadgetView.part_list(look):
				var lk := RoomKit.load_kit(String(look.kit)) if look.has("kit") else kit
				var m := RoomKit.part_mesh(part, lk)
				if m == null:
					bad.append("%s：部品 %s が無い" % [p.id, part])
				elif m.get_surface_count() > 4:
					bad.append("部品 %s の材質が %d" % [part, m.get_surface_count()])
	h.expect(count >= 25, "遺構の仕掛けを全部見た（足場 9・扉 6・スイッチ 5・壊せる物 5 = 25 以上。数えた数：%d）" % count)
	h.expect(bad.is_empty(), "どの仕掛けにも部品がある（%s）" % [bad])


## 天板：上の面の高さは当たり判定の箱の上の面とちょうど同じ、輪郭は 2 cm 以内。部品の無い所に出っ張りが無い
func test_gadgets_deck_top_and_outline_match_collision() -> void:
	var table := GadgetView.looks()
	for n in table:
		var look: Dictionary = table[n]
		if look.type != "mover":
			continue
		var size := RoomGeo.v3(look.size)
		var kit := RoomKit.load_kit("ruins_b3")
		var top := -INF
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for part in look.body:
			for v in _verts(part, kit):
				top = maxf(top, v.y)
				if v.y > size.y - 0.03:
					lo = lo.min(Vector2(v.x, v.z))
					hi = hi.max(Vector2(v.x, v.z))
		h.near(top, size.y, 0.001, "%s の一番高い面は当たり判定の上の面" % n)
		h.near(hi.x - lo.x, size.x, 0.02, "%s の幅は当たり判定と同じ" % n)
		h.near(hi.y - lo.y, size.z, 0.02, "%s の奥行きは当たり判定と同じ" % n)
		h.expect(absf(hi.x + lo.x) < 0.01 and absf(hi.y + lo.y) < 0.01, "%s の天板は真ん中にある" % n)
		for part in look.get("lamps", []):
			for v in _verts(part, kit):
				if absf(v.x) > size.x * 0.5 + 0.02 or absf(v.z) > size.z * 0.5 + 0.02 or v.y > size.y - 0.02:
					h.expect(false, "%s の灯が天板から出ている（%s）" % [n, v])
					break


## 動いている間も、天板は GameSim の足場と同じ所にある（両端と途中）。動力の無い間は灯が消えている
func test_gadgets_movers_follow_the_sim() -> void:
	for c in [["ch1.r12", "ch1.r12.p1", ["ch1.drive_powered"]], ["ch1.r13", "ch1.r13.lift1", ["ch1.drive_powered"]],
			["ch1.r13", "ch1.r13.lift2", ["ch1.drive_powered"]], ["ch1.r15", "ch1.r15.p1", []], ["ch1.r16", "ch1.r16.lift_powered", ["ch1.ordo_restarted"]]]:
		var g := _game(c[0], c[2])
		var v := _view(g)
		var m: Props.Mover = _by_id(g.movers, c[1])
		h.expect(m != null and v.claims(m) and v.missing.is_empty(), "%s は部品で描かれる" % c[1])
		if m == null:
			h.free_game(g)
			continue
		var it: Dictionary = v.item(m)
		for at in [m.from, m.to, m.from.lerp(m.to, 0.37)]:
			m.pos = at
			v.sync(g, 1.0 / 60.0)
			h.expect(v.shown(it.move[0][0]).origin.is_equal_approx(at), "%s の天板は足場の位置 %s にある" % [c[1], at])
		h.expect(v.lamp_state(m) == "on", "%s は動力があるので灯が点いている" % c[1])
		h.free_game(g)
	var g2 := _game("ch1.r12", [])
	var v2 := _view(g2)
	var p1: Props.Mover = _by_id(g2.movers, "ch1.r12.p1")
	h.expect(v2.lamp_state(p1) == "off", "動力の無い足場の灯は消えている")
	g2.set_flag("ch1.drive_powered")
	v2.sync(g2, 1.0 / 60.0)
	h.expect(v2.lamp_state(p1) == "on", "動力が入ると足場の灯が点く")
	h.free_game(g2)


## 扉：閉じている間は板が口をふさいで灯は赤、開くと 0.5 秒で板が壁・床の中へ。もう開いている扉は入ったときから開いた姿
func test_gadgets_doors_follow_state() -> void:
	for c in [["ch1.r04", "ch1.r04.door"], ["ch1.r07", "ch1.r07.seal"], ["ch1.r09", "ch1.r09.door"], ["ch1.r10", "ch1.r10.door"], ["ch1.r18", "ch1.r18.door"], ["ch1.r19", "ch1.r19.furnace"]]:
		var g := _game(c[0], [])
		var v := _view(g)
		var d: Props.Door = _by_id(g.doors, c[1])
		h.expect(v.claims(d), "%s は部品で描かれる" % c[1])
		var it: Dictionary = v.item(d)
		h.expect(not d.is_open and it.amt == 0.0 and v.lamp_state(d) == "locked", "%s は閉じていて灯が赤い" % c[1])
		var shut: Array = it.leaves.map(func(e): return v.shown(e[0]).origin)
		d.is_open = true
		for i in 31:
			v.sync(g, 1.0 / 60.0)
		h.expect(is_equal_approx(it.amt, 1.0) and v.lamp_state(d) == "on", "%s は 0.5 秒で開ききって灯が琥珀" % c[1])
		var ends: Array = it.leaves.map(func(e): return v.shown(e[0]).origin)
		var moved := true
		for i in ends.size():
			moved = moved and (ends[i] as Vector3).distance_to(shut[i]) > 2.0
		h.expect(moved, "%s の板はどれも 2 m より大きく動く" % c[1])
		h.free_game(g)
		var g2 := _game(c[0], ["door." + String(c[1])])
		var v2 := _view(g2)
		var d2: Props.Door = _by_id(g2.doors, c[1])
		var it2: Dictionary = v2.item(d2)
		h.expect(d2.is_open and it2.amt == 1.0 and v2.lamp_state(d2) == "on", "%s はもう開いていれば、入ったときから開いた姿" % c[1])
		var same := true
		for i in ends.size():
			same = same and v2.shown(it2.leaves[i][0]).origin.is_equal_approx(ends[i])
		h.expect(same, "%s の開いた位置は、開けたときと同じ" % c[1])
		h.free_game(g2)


## スイッチ：切は暗い琥珀、入は明るい琥珀と光の輪。輪は撃つと回る。もう入っているスイッチは入ったときから入の姿。残骸は片付くと消える
func test_gadgets_switches_follow_state() -> void:
	for c in [["ch1.r04", "ch1.r04.v1"], ["ch1.r12", "ch1.r12.s1"], ["ch1.r10", "ch1.r10.valve"], ["ch1.training", "ch1.tg1"]]:
		var g := _game(c[0], [])
		var v := _view(g)
		var s: Props.Switch = _by_id(g.switches, c[1])
		h.expect(v.claims(s), "%s は部品で描かれる" % c[1])
		var it: Dictionary = v.item(s)
		h.expect(v.lamp_state(s) == "target", "%s は切：撃つ的の暗い琥珀" % c[1])
		var before: Transform3D = v.shown(it.spin[0][0])
		h.expect(it.on.all(func(e): return v.shown(e[0]) == GadgetView.GONE), "%s の光の輪は、入るまで見えない" % c[1])
		s.on = true
		v.sync(g, 0.3)
		h.expect(v.lamp_state(s) == "on", "%s は入：明るい琥珀" % c[1])
		h.expect(not v.shown(it.spin[0][0]).is_equal_approx(before), "%s の輪は入ると回る" % c[1])
		h.expect(it.on.all(func(e): return v.shown(e[0]) != GadgetView.GONE), "%s の光の輪が出る" % c[1])
		h.free_game(g)
		var g2 := _game(c[0], ["switch." + String(c[1])])
		var v2 := _view(g2)
		var s2: Props.Switch = _by_id(g2.switches, c[1])
		h.expect(s2.on and v2.item(s2).amt == 1.0 and v2.lamp_state(s2) == "on", "%s はもう入っていれば、入ったときから入の姿" % c[1])
		h.free_game(g2)
	var g3 := _game("ch1.training", ["switch.ch1.w1"])
	var v3 := _view(g3)
	var w1: Props.Switch = _by_id(g3.switches, "ch1.w1")
	var w2: Props.Switch = _by_id(g3.switches, "ch1.w2")
	h.expect(v3.shown(v3.item(w1).body[0][0]) == GadgetView.GONE and v3.shown(v3.item(w2).body[0][0]) != GadgetView.GONE, "片付けた残骸は消え、まだの残骸は残る")
	h.free_game(g3)


## 見える球・輪の大きさは、撃つ当たりの半径と同じくらい（外の輪が半径から 5 cm 以内）
func test_gadgets_switch_size_matches_hit_radius() -> void:
	var kit := RoomKit.load_kit("ruins_b1")
	for c in [["orb", "ruins/g_orb_cage"], ["valve", "ruins/g_valve_wheel"]]:
		var look: Dictionary = GadgetView.looks()[c[0]]
		var r := 0.0
		for v in _verts(c[1], kit):
			r = maxf(r, Vector2(v.x, v.y).length() if c[0] == "valve" else absf(v.x))
		h.near(r, float(look.radius), 0.05, "%s の外の輪は撃つ当たりの半径" % c[0])


## 壊せる物：壊れる前・ドリルの震え・壊れた後。壊れた後の部品は 0.3 m より高い所に、口の縁 0.35 m より内側の物が無い（通り抜けられる）
func test_gadgets_breakables_follow_state() -> void:
	for c in [["ch1.r12", "ch1.r12.crack"], ["ch1.r19", "ch1.r19.pillar_0"]]:
		var g := _game(c[0], [])
		var v := _view(g)
		var b: Props.Breakable = _by_id(g.breakables, c[1])
		h.expect(v.claims(b), "%s は部品で描かれる" % c[1])
		var it: Dictionary = v.item(b)
		h.expect(v.shown(it.body[0][0]) != GadgetView.GONE and v.shown(it.broken[0][0]) == GadgetView.GONE, "%s は壊れる前の姿" % c[1])
		var still: Vector3 = v.shown(it.body[0][0]).origin
		b.progress = 0.4
		var far := 0.0
		for i in 12:
			v.sync(g, 1.0 / 60.0)
			far = maxf(far, v.shown(it.body[0][0]).origin.distance_to(still))
		h.between(far, 0.005, 0.021, "%s は削られている間、2 cm までの幅で震える" % c[1])
		g.break_breakable(b)
		v.sync(g, 1.0 / 60.0)
		h.expect(v.shown(it.body[0][0]) == GadgetView.GONE and v.shown(it.broken[0][0]) != GadgetView.GONE, "%s は壊れた後の姿に替わる" % c[1])
		h.free_game(g)
	# 入ったときにもう壊れている壁（セーブに残る）。ボスの柱はセーブしないので、入り直すと元に戻る
	var g2 := _game("ch1.r12", ["broken.ch1.r12.crack"])
	var v2 := _view(g2)
	var it2: Dictionary = v2.item(_by_id(g2.breakables, "ch1.r12.crack")) if _by_id(g2.breakables, "ch1.r12.crack") != null else {}
	h.expect(not it2.is_empty() and v2.shown(it2.broken[0][0]) != GadgetView.GONE and v2.shown(it2.body[0][0]) == GadgetView.GONE, "もう壊れた壁は、入ったときから壊れた姿")
	h.free_game(g2)
	var kit := RoomKit.load_kit("ruins_b3")
	var bad := 0
	for p in _verts("ruins/g_crack_wall_broken", kit):
		if p.y > 0.3 + 0.001 and p.z > -0.4 and absf(p.x) < 2.0 - 0.351 and p.y < 4.0 - 0.351:
			bad += 1
	h.expect(bad == 0, "壊れた壁の口に、0.3 m より高い物が残っていない（%d 点）" % bad)
	var top := 0.0
	for p in _verts("ruins/g_boss_pillar_broken", RoomKit.load_kit("ruins_b4")):
		top = maxf(top, p.y)
	h.expect(top <= 0.301, "壊れた柱の残りは 0.3 m まで（%.2f m）" % top)


## 部品の無い部屋（試しの部屋など）は、今までどおり箱・球で描く
func test_gadgets_fall_back_to_boxes_without_kit() -> void:
	var table := GadgetView.looks()
	h.expect(GadgetView.look_name({"type": "door", "size": [6, 4, 0.6]}, {}, table) == "", "キットの無い部屋の扉は箱")
	h.expect(GadgetView.look_name({"type": "door", "size": [3, 3, 0.3]}, RoomKit.load_kit("ruins_b1"), table) == "", "大きさの合う形が無い扉は箱")
	h.expect(GadgetView.look_name({"type": "door", "size": [6, 4, 0.6], "part": "town/gate_door"}, RoomKit.load_kit("town"), table) == "", "部品 1 つの扉（町の門）は PropsView が描く")
	h.expect(GadgetView.look_name({"type": "switch", "mode": "shoot"}, RoomKit.load_kit("ruins_b2"), table) == "orb", "遺構の撃つスイッチの初めの形は動力の球")

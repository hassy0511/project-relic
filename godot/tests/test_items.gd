extends RefCounted
## 手で触れる物の見た目（ItemView：宝箱・セーブビーコン・レバー・置いてある物・敵が落とす物。部品 assets/kit/props）。
## 第 1 章の部屋のどれにも部品があり（灰色の箱・光の玉に戻っていない）、入ったときの姿が状態どおりで、当たり判定と合い、動きが壁・床・台に入らない。

var h: TestHelpers

const FLOOR := 0.2        # 敵が落とす物の位置は床の 0.2 m 上（GameSim._update_pickups）


func _init(helpers: TestHelpers) -> void:
	h = helpers


func _game() -> GameSim:
	var g := GameSim.new()
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.size = Vector2i(2, 2)
	h.tree.root.add_child(vp)
	vp.add_child(g)
	g.setup({"world": World.load_manifest("res://content/world.json"), "tuning": TestHelpers.default_tuning(), "seed": 1})
	g.god_mode = true
	return g


## 部屋に入って見た目を作る（main と同じ PropsView → ItemView）
func _view(g: GameSim, room: String, flags: Array = []) -> PropsView:
	for f in flags:
		g.set_flag(f)
	g.load_room(room, "")
	var v := PropsView.new()
	h.tree.root.add_child(v)
	v.build(g)
	return v


static func _verts(m: Mesh) -> PackedVector3Array:
	return m.get_faces()


## 宝箱・ビーコン・端末・置いてある物を、再始動の前と後の全部の部屋で数える：どれにも部品がある
func test_items_ch1_parts() -> void:
	var g := _game()
	await h.settle()
	var n := {"chest": 0, "beacon": 0, "terminal": 0, "loot": 0}
	var lacking := []
	for flags in [[], ["ch1.ordo_restarted"]]:
		for id in g.world.rooms:
			if not String(id).begins_with("ch1."):
				continue
			var v := _view(g, id, flags)
			var iv := v._items
			for c in g.chests:
				n.chest += 1
				if not iv._chests.get(c.id, {}).has("mat"):
					lacking.append(c.id)
			for b in g.beacons:
				n.beacon += 1
				if not iv._beacons.has(b.id):
					lacking.append(b.id)
			for t in g.terminals:
				n.terminal += 1
				var hidden: bool = g.room.props.any(func(p): return p.get("id", "") == t.id and p.get("hide", false))
				if not hidden and not iv._levers.has(t.id):
					lacking.append(t.id)
			for lt in g.loot:
				n.loot += 1
				var m := iv.mesh(ItemView.loot_part(lt.contents))
				if m == null or iv._loot[lt].node.mesh != m:
					lacking.append(lt.id)
			v.free()
	h.expect(lacking.is_empty(), "第 1 章の宝箱・ビーコン・端末・置いてある物のどれにも部品がある（無い：%s）" % [lacking])
	h.expect(n.chest == 14 and n.beacon == 6 and n.loot == 13, "数えた物（2 回分）：%s" % [n])
	h.free_game(g)


## 入ったときの姿：開けた箱は開いている、使ったビーコンは起動、引いたレバーは倒れている。そのあとの変わり目も動く
func test_items_states() -> void:
	var g := _game()
	await h.settle()
	var v := _view(g, "ch1.r14")
	var c: Dictionary = v._items._chests["ch1.r14.chest1"]
	h.expect(c.amt == 0.0 and c.lid.transform.is_equal_approx(ItemView.lid_pose(0.0)) and c.light.light_energy > 1.0, "まだの箱は閉じて明かりがある")
	g.chests[0].opened = true
	for i in 60:
		v.sync(g, 1.0 / 60.0)
	h.expect(c.lid.transform.is_equal_approx(ItemView.lid_pose(1.0)) and c.light.light_energy == 0.0, "開けると 1 秒で開ききり、明かりが消える")
	v.free()
	v = _view(g, "ch1.r14", ["chest.ch1.r14.chest1"])
	c = v._items._chests["ch1.r14.chest1"]
	h.expect(c.amt == 1.0 and c.lid.transform.is_equal_approx(ItemView.lid_pose(1.0)) and c.light.light_energy == 0.0, "開けた箱は入ったときから開いている")
	v.free()
	v = _view(g, "ch1.r11")
	h.expect(v._items._beacons["ch1.r11.bc"].k == 0.0, "使う前のビーコンは待機")
	v.free()
	v = _view(g, "ch1.r11", ["beacon.ch1.r11.bc"])
	var glow: float = v._items._beacons["ch1.r11.bc"].mat.get_shader_parameter("glow")
	h.expect(v._items._beacons["ch1.r11.bc"].k == 1.0 and glow > ItemView.BEACON_IDLE * 2.0, "使ったビーコンは起動（%.2f）" % glow)
	v.free()
	v = _view(g, "ch1.r17")
	var lv: Dictionary = v._items._levers["ch1.r17.lever"]
	h.near(lv.arm.rotation.x, ItemView.LEVER_UP, 0.001, "引く前のレバーは上")
	g.set_flag("ch1.shortcut_open")
	for i in 60:
		v.sync(g, 1.0 / 60.0)
	h.near(lv.arm.rotation.x, ItemView.LEVER_DOWN, 0.001, "引くと 1 秒で倒れる")
	v.free()
	v = _view(g, "ch1.r17")
	h.near(v._items._levers["ch1.r17.lever"].arm.rotation.x, ItemView.LEVER_DOWN, 0.001, "引いたレバーは入ったときから倒れている")
	v.free()
	v = _view(g, "ch1.r14", ["got.ch1.r14.lifecore"])
	h.expect(not v._items._loot[g.loot[0]].node.visible, "取った物は見えない")
	v.free()
	h.free_game(g)


## 当たり判定との合い：箱の上の面 0.8 m・台の上の面 1.2 m、外の形は当たり判定の箱の 2.5 cm 以内。当たり判定の無いビーコンは 0.3 m より低く、
## 踏む所（ハルが戻る真ん中から 0.5 m）は床の 3 cm 以内
func test_items_fit_collision() -> void:
	var iv := ItemView.new()
	var body := iv.mesh(ItemView.CHEST_BODY).get_aabb()
	var lid: AABB = ItemView.lid_pose(0.0) * iv.mesh(ItemView.CHEST_LID).get_aabb()
	var chest := body.merge(lid)
	h.near(chest.end.y, 0.8, 0.005, "宝箱の上の面")
	h.expect(absf(chest.size.x - 1.2) < 0.05 and chest.position.z > -0.415 and chest.end.z < 0.43, "宝箱の外の形（%s）" % chest)
	var lever := iv.mesh(ItemView.LEVER).get_aabb()
	h.near(lever.end.y, 1.2, 0.005, "レバーの台の上の面")
	h.expect(absf(lever.size.x - 0.8) < 0.05 and lever.position.z > -0.325 and lever.end.z < 0.325, "レバーの台の外の形（%s）" % lever)
	for a in [ItemView.LEVER_UP, ItemView.LEVER_DOWN]:
		var arm: AABB = Transform3D(Basis(Vector3.RIGHT, a), ItemView.LEVER_PIVOT) * iv.mesh(ItemView.LEVER_ARM).get_aabb()
		h.expect(arm.end.z < 0.325 and arm.position.y > 0.12 and arm.end.y < 1.06, "止まっているレバーの腕は台の中（%s）" % arm)
	var high := 0.0
	for p in _verts(iv.mesh(ItemView.BEACON)):
		if Vector2(p.x, p.z).length() < 0.5:
			high = maxf(high, p.y)
	h.expect(iv.mesh(ItemView.BEACON).get_aabb().end.y < 0.3 and high < 0.03, "ビーコンは低い（%.2f、立つ所 %.3f）" % [iv.mesh(ItemView.BEACON).get_aabb().end.y, high])
	iv.free()


## 蓋の動き：開く間も開ききっても、身・部屋の形（壁・台・飾りの箱）に入らず、箱の上の面より下では後ろの面から出ない
func test_items_lid_clear() -> void:
	var g := _game()
	await h.settle()
	var iv := ItemView.new()
	var verts := {}
	for p in _verts(iv.mesh(ItemView.CHEST_LID)):
		verts[p] = true
	var low := []
	for i in range(1, 21):
		var x := ItemView.lid_pose(i / 20.0)
		for p in verts:
			var q: Vector3 = x * p
			if q.y < 0.53 and absf(q.x) > 0.51 or (q.y < 0.79 and q.z < -0.44):
				low.append("%s（%.2f）" % [q, i / 20.0])
	h.expect(low.is_empty(), "蓋は身の縁にも後ろの面にも入らない（%s）" % [low.slice(0, 4)])
	var bad := []
	var n := 0
	for id in g.world.rooms:
		if not String(id).begins_with("ch1."):
			continue
		var room: Dictionary = g.world.room(id)
		for c in room.get("props", []).filter(func(p): return p.type == "chest"):
			n += 1
			var root := Transform3D(Basis(Vector3.UP, float(c.yaw) * U.DEG), RoomGeo.v3(c.pos))
			for s in room.geometry:
				if s.get("t", "box") != "box":
					continue
				var size := RoomGeo.v3(s.size)
				# 描かない箱（壁の飾りの当たり判定）は、見える壁がその 5 cm 以上奥にある（r10 の b2_wall の中ほど）
				var slack := 0.05 if s.get("hide", false) else 0.01
				if size[size.min_axis_index()] < slack * 2.0 + 0.01:
					continue
				var box := AABB(RoomGeo.v3(s.pos) - Vector3(size.x * 0.5, 0, size.z * 0.5), size).grow(-slack)
				for i in range(0, 21):
					var x := root * ItemView.lid_pose(i / 20.0)
					if verts.keys().any(func(p): return box.has_point(x * p)):
						bad.append("%s が %s に入る（%.2f）" % [c.id, s.pos, i / 20.0])
						break
	h.expect(n == 7 and bad.is_empty(), "%d 個の宝箱の蓋が部屋の形に入らない（%s）" % [n, bad])
	iv.free()
	h.free_game(g)


## 敵が落とす物：3 種とも部品があり、揺れても床に入らない。置いてある物も床に入らない。拾う物は描画 1 回（面 1 つ）
func test_items_pickups() -> void:
	var g := _game()
	await h.settle()
	var v := _view(g, "ch1.r04")
	var iv := v._items
	for kind in ["cells", "energy", "repair"]:
		g.spawn_pickup(kind, 1, Vector3(0, FLOOR, 0))
	v.sync(g, 0.0)
	h.expect(iv._pickups.size() == 3, "落とした物 3 つが見える（%d）" % iv._pickups.size())
	var parts := {}
	for k in iv._pickups:
		var m: MeshInstance3D = iv._pickups[k]
		parts[m.get_meta("part", "")] = true
		var low := FLOOR + ItemView.PICKUP_Y - ItemView.PICKUP_BOB + m.mesh.get_aabb().position.y * m.scale.y
		h.expect(low >= 0.0 and m.mesh.get_surface_count() == 1, "%s は床に入らない（%.3f）、面 1 つ" % [k.kind, low])
	h.expect(parts.size() == 3 and not parts.has(""), "3 種の部品（%s）" % [parts.keys()])
	for k in g.pickups:
		k.collected = true
	g.pickups.clear()
	v.sync(g, 0.0)
	h.expect(iv._pickups.is_empty(), "取った物は消える")
	for part in ItemView.SIZE:
		var m := iv.mesh(part)
		h.expect(m != null and m.get_surface_count() == 1, "%s がある（面 1 つ）" % part)
		if m != null:
			var half: float = m.get_aabb().size.y * 0.5 * ItemView.SIZE[part]
			h.expect(ItemView.LOOT_Y - ItemView.LOOT_BOB - half > 0.05, "%s は浮いたまま床に入らない" % part)
	v.free()
	h.free_game(g)

class_name GadgetView
extends Node3D
## 仕掛け（動く足場・扉・スイッチ・壊せる壁と柱）の見た目を、キットの部品（GLB）で描く。当たり判定・動きは GameSim のまま（読むだけ）。
## どの形（look）で描くか：部屋の JSON の "part"（形の名前）、無ければ部屋のキットの "gadgets"（種類ごとの形の名前の一覧）から、
## 種類・大きさ（"size"）・スイッチの "mode" の合う最初の形。無い物は PropsView が今までどおりの箱・球で描く。
## 形は content/gadgets.json（書き方は docs/design/42_コンテンツの書き方.md の 3.1、部品は tools/blender/kit/ruins_gimmicks.py）。
## 軽さのため、同じ部品・同じ状態の物は 1 つの MultiMesh にまとめる（動く物も。物理の補間は MultiMesh がする）。
## 灯は別の部品で、点く・消える・鍵のかかった赤を、キットの材質 amber・red とその暗い写しの差し替えで出す。

const LOOKS_PATH := "res://content/gadgets.json"
## 灯の消えた色（琥珀のガラスが暗く沈む）と、撃つ球の「まだ入っていない」色（的だと分かる明るさは残す）
const OFF_COLOR := Color("#7a5226")
const OFF_ENERGY := 0.12
const TARGET_COLOR := Color("#ac6114")
const TARGET_ENERGY := 0.45
## 壊した・片付けた物を消す（大きさ 0 の変換）
const GONE := Transform3D(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)

var _batches := {}      # 鍵 → Batch
var _items: Array = []  # 物ごとの動かし方（Dictionary）
var _claimed := {}      # GameSim の物 → true（PropsView が箱を描かない物）
var _game: GameSim
var _kit: Dictionary = {}
var _mats := {}         # "キット|状態" → Material
var _time := 0.0
## 形の名前があるのに部品の無い物（テストと撮影の確かめ）
var missing: Array = []


## 同じ部品・同じ状態の物の集まり（MultiMesh 1 つ）
class Batch:
	var mesh: Mesh
	var node: MultiMeshInstance3D
	var xf: Array = []
	var last: Array = []

	func add(x: Transform3D) -> int:
		xf.append(x)
		return xf.size() - 1


static func looks() -> Dictionary:
	var data: Dictionary = U.load_json(LOOKS_PATH) if FileAccess.file_exists(LOOKS_PATH) else {}
	return data.get("looks", {})


## 部屋の物 p（props の 1 つ）を描く形の名前（無ければ ""）
static func look_name(p: Dictionary, kit: Dictionary, table: Dictionary) -> String:
	var want := String(p.get("part", ""))
	if want != "":
		return want if table.has(want) else ""
	var type := String(p.get("type", ""))
	for n in kit.get("data", {}).get("gadgets", {}).get(type, []):
		var l: Dictionary = table.get(n, {})
		if l.get("type", "") != type:
			continue
		if l.has("mode") and String(l.mode) != String(p.get("mode", "shoot")):
			continue
		if l.has("size") and not RoomGeo.v3(l.size).is_equal_approx(RoomGeo.v3(p.get("size", [0, 0, 0]))):
			continue
		return n
	return ""


func claims(o) -> bool:
	return _claimed.has(o)


func build(game: GameSim) -> void:
	_game = game
	_kit = RoomKit.load_kit(String(game.room.get("kit", "")))
	var table := looks()
	var by_id := {}
	for p in game.room.get("props", []):
		if p.has("id") and game.prop_on(p):
			by_id[String(p.id)] = p
	for m in game.movers:
		_with_look(m, by_id, table, _add_mover)
	for d in game.doors:
		_with_look(d, by_id, table, _add_door)
	for s in game.switches:
		_with_look(s, by_id, table, _add_switch)
	for b in game.breakables:
		_with_look(b, by_id, table, _add_breakable)
	_commit()
	_update(0.0, true)
	for b: Batch in _batches.values():
		for i in b.xf.size():
			b.node.multimesh.reset_instance_physics_interpolation(i)


func _with_look(o, by_id: Dictionary, table: Dictionary, fn: Callable) -> void:
	var p: Dictionary = by_id.get(String(o.id), {})
	var n := look_name(p, _kit, table)
	if n == "":
		return
	var look: Dictionary = table[n]
	for path in part_list(look):
		if RoomKit.part_mesh(path, _look_kit(look)) == null:
			missing.append(path)
	if not missing.is_empty():
		push_warning("仕掛けの部品が無い（%s）：%s" % [o.id, ", ".join(missing)])
		return
	_claimed[o] = true
	fn.call(o, p, look)


## 形が使う部品の名前の一覧
static func part_list(look: Dictionary) -> Array:
	var out: Array = []
	for k in ["body", "fixed", "lamps", "fixed_lamps", "broken", "on"]:
		for e in look.get(k, []):
			out.append(String(e) if e is String else String(e.part))
	for k in ["leaves", "spin"]:
		for e in look.get(k, []):
			out.append(String(e.part))
			if e.has("lamp"):
				out.append(String(e.lamp))
	return out


## 部品の材質を取るキット：形に "kit" があればそれ（町に置く遺物の球は遺構の材質で）、無ければ部屋のキット
func _look_kit(look: Dictionary) -> Dictionary:
	return RoomKit.load_kit(String(look.kit)) if look.has("kit") else _kit


# ---------------------------------------------------------------- 組み立て

## 部品 1 つを置く。state：材質の差し替えの組（"" なら部品の材質のまま）。返り値 [Batch, 番号]
func _put(part: String, look: Dictionary, xf: Transform3D, state := "") -> Array:
	var key := "%s|%s" % [part, state]
	if not _batches.has(key):
		var b := Batch.new()
		b.mesh = RoomKit.part_mesh(part, _look_kit(look))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = key.replace("/", "_").replace("|", "__").replace(".", "_").replace(":", "_")
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if state == "shadow":
			b.mesh = _one_surface(b.mesh)
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		b.node = mmi
		_batches[key] = b
	var batch: Batch = _batches[key]
	return [batch, batch.add(xf)]


## 影だけの物の形：材質の面を 1 つにまとめる（影の描画は面の数だけ増えるので、4 回が 1 回になる）。
## 影を落とすのは、動く足場の天板と、壊れる前の柱・壁だけ（前の箱と同じ）
static func _one_surface(m: Mesh) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in m.get_surface_count():
		st.append_from(m, i, Transform3D.IDENTITY)
	return st.commit()


func _commit() -> void:
	for key in _batches:
		var b: Batch = _batches[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = b.mesh
		mm.instance_count = b.xf.size()
		b.node.multimesh = mm
		b.last.resize(b.xf.size())
		add_child(b.node)
		for i in b.xf.size():
			mm.set_instance_transform(i, b.xf[i])
			b.last[i] = b.xf[i]


## 動いた物だけ、MultiMesh の変換を入れる
func _flush() -> void:
	for b: Batch in _batches.values():
		var any := false
		for i in b.xf.size():
			if b.xf[i] != b.last[i]:
				b.node.multimesh.set_instance_transform(i, b.xf[i])
				b.last[i] = b.xf[i]
			any = any or b.xf[i] != GONE
		b.node.visible = any


static func _entry_xf(e) -> Transform3D:
	if e is String:
		return Transform3D.IDENTITY
	var basis := Basis(Vector3.UP, float(e.get("yaw", 0.0)) * U.DEG)
	if e.has("roll"):
		basis = basis * Basis(Vector3.BACK, float(e.roll) * U.DEG)
	return Transform3D(basis, RoomGeo.v3(e.get("at", [0, 0, 0])))


static func _part_of(e) -> String:
	return e if e is String else String(e.part)


static func _root(pos: Vector3, yaw: float, p: Dictionary) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw + float(p.get("part_yaw", 0.0)) * U.DEG), pos)


## 動く足場：body・lamps は足場と一緒に、fixed は始点に。spin は足場と一緒に動きながら（"fixed": true なら始点のまま）動いた長さだけ回る
func _add_mover(m: Props.Mover, p: Dictionary, look: Dictionary) -> void:
	var it := {"kind": "mover", "o": m, "move": [], "spin": [], "root": _root(Vector3.ZERO, 0.0, p), "lamps": []}
	var at := _root(m.pos, 0.0, p)
	var state := "power:" + str(m.cond)
	for e in look.get("body", []):
		it.move.append([_put(_part_of(e), look, at * _entry_xf(e)), _entry_xf(e)])
		it.move.append([_put(_part_of(e), look, at * _entry_xf(e), "shadow"), _entry_xf(e)])
	for e in look.get("lamps", []):
		var h := _put(_part_of(e), look, at * _entry_xf(e), state)
		it.move.append([h, _entry_xf(e)])
		it.lamps.append(h[0])
	for e in look.get("fixed", []):
		_put(_part_of(e), look, _root(m.from, 0.0, p) * _entry_xf(e))
	for e in look.get("spin", []):
		it.spin.append([_put(String(e.part), look, at * _entry_xf(e)), _entry_xf(e), RoomGeo.v3(e.get("axis", [0, 0, 1])).normalized(),
			float(e.get("turn", 360.0)) * U.DEG, bool(e.get("fixed", false))])
	_items.append(it)


## 扉：leaves は開くと slide（m）だけ動く板。lamp は板の灯、fixed は枠、fixed_lamps は枠の灯（鍵のかかっている間＝赤、外れた・開いた＝琥珀）
func _add_door(d: Props.Door, p: Dictionary, look: Dictionary) -> void:
	var root := _root(d.pos, d.yaw, p)
	var it := {"kind": "door", "o": d, "root": root, "leaves": [], "lamps": [], "amt": 1.0 if d.is_open else 0.0}
	for e in look.get("fixed", []):
		_put(_part_of(e), look, root * _entry_xf(e))
	for e in look.get("fixed_lamps", []):
		it.lamps.append(_put(_part_of(e), look, root * _entry_xf(e), "door:" + d.id)[0])
	for e in look.get("leaves", []):
		var slide := RoomGeo.v3(e.get("slide", [0, 0, 0]))
		it.leaves.append([_put(String(e.part), look, root * _entry_xf(e)), _entry_xf(e), slide])
		if e.has("lamp"):
			var h := _put(String(e.lamp), look, root * _entry_xf(e), "door:" + d.id)
			it.leaves.append([h, _entry_xf(e), slide])
			it.lamps.append(h[0])
	_items.append(it)


## スイッチ：body・fixed は動かない籠・台、lamps は球（切＝暗い琥珀、入＝明るい琥珀）、spin は入ると回って止まる輪（lamp はその上の灯）、
## on は入った後だけ見える光。"radius"：部品を作った半径（部屋の "radius" に合わせて大きさを変える）。"gone": true なら入ると消える（片付ける残骸）
func _add_switch(s: Props.Switch, p: Dictionary, look: Dictionary) -> void:
	var root := _root(s.pos, 0.0, p)
	if look.has("radius"):
		root.basis = root.basis.scaled(Vector3.ONE * (s.radius / float(look.radius)))
	var it := {"kind": "switch", "o": s, "root": root, "body": [], "spin": [], "lamps": [], "on": [], "gone": bool(look.get("gone", false)), "amt": 1.0 if s.on else 0.0}
	for e in look.get("body", []) + look.get("fixed", []):
		it.body.append([_put(_part_of(e), look, root * _entry_xf(e)), root * _entry_xf(e)])
	for e in look.get("on", []):
		var h := _put(_part_of(e), look, root * _entry_xf(e), "on")
		_lamp(h[0], "on")
		it.on.append([h, root * _entry_xf(e)])
	for e in look.get("lamps", []):
		var h := _put(_part_of(e), look, root * _entry_xf(e), "switch:" + s.id)
		it.body.append([h, root * _entry_xf(e)])
		it.lamps.append(h[0])
	for e in look.get("spin", []):
		var axis := RoomGeo.v3(e.get("axis", [0, 0, 1])).normalized()
		var turn := float(e.get("turn", 360.0)) * U.DEG
		it.spin.append([_put(String(e.part), look, root * _entry_xf(e)), root * _entry_xf(e), axis, turn])
		if e.has("lamp"):
			var h := _put(String(e.lamp), look, root * _entry_xf(e), "switch:" + s.id)
			it.spin.append([h, root * _entry_xf(e), axis, turn])
			it.lamps.append(h[0])
	_items.append(it)


## 壊せる物：body・lamps（琥珀の印）は壊れる前、broken は壊れた後
func _add_breakable(b: Props.Breakable, p: Dictionary, look: Dictionary) -> void:
	var root := _root(b.center - Vector3(0, b.size.y * 0.5, 0), b.yaw, p)
	var it := {"kind": "breakable", "o": b, "root": root, "body": [], "broken": []}
	for k in ["body", "broken"]:
		for e in look.get(k, []):
			it[k].append([_put(_part_of(e), look, root * _entry_xf(e)), root * _entry_xf(e)])
			if k == "body":
				it[k].append([_put(_part_of(e), look, root * _entry_xf(e), "shadow"), root * _entry_xf(e)])
	for e in look.get("lamps", []):
		var h := _put(_part_of(e), look, root * _entry_xf(e), "on")
		_lamp(h[0], "on")
		it.body.append([h, root * _entry_xf(e)])
	_items.append(it)


# ---------------------------------------------------------------- 毎刻み（GameSim を読むだけ）

func sync(_g: GameSim, dt: float) -> void:
	_update(dt, false)


func _update(dt: float, first: bool) -> void:
	_time += dt
	for it in _items:
		match it.kind:
			"mover":
				_sync_mover(it, first)
			"door":
				_sync_door(it, dt)
			"switch":
				_sync_switch(it, dt)
			"breakable":
				_sync_breakable(it)
	_flush()


func _set_xf(h: Array, x: Transform3D) -> void:
	(h[0] as Batch).xf[h[1]] = x


func _sync_mover(it: Dictionary, _first: bool) -> void:
	var m: Props.Mover = it.o
	var root: Transform3D = Transform3D(it.root.basis, m.pos)
	for e in it.move:
		_set_xf(e[0], root * e[1])
	if not it.spin.is_empty():
		var run := m.from.distance_to(m.pos)
		for e in it.spin:
			var base: Transform3D = (Transform3D(it.root.basis, m.from) if e[4] else root) * (e[1] as Transform3D)
			_set_xf(e[0], base * Transform3D(Basis(e[2], run * e[3]), Vector3.ZERO))
	var on := Cond.eval(m.cond, _game)
	for b: Batch in it.lamps:
		_lamp(b, "on" if on else "off")


func _sync_door(it: Dictionary, dt: float) -> void:
	var d: Props.Door = it.o
	it.amt = U.approach(it.amt, 1.0 if d.is_open else 0.0, dt * 2.0)
	for e in it.leaves:
		_set_xf(e[0], it.root * Transform3D(Basis.IDENTITY, (e[2] as Vector3) * float(it.amt)) * (e[1] as Transform3D))
	# 灯：鍵がかかっている間は赤、鍵が外れた・開いたら琥珀
	var free := d.is_open or Cond.eval(d.lock, _game)
	for b: Batch in it.lamps:
		_lamp(b, "on" if free else "locked")


func _sync_switch(it: Dictionary, dt: float) -> void:
	var s: Props.Switch = it.o
	it.amt = U.approach(it.amt, 1.0 if s.on else 0.0, dt / 1.2)
	for e in it.body:
		_set_xf(e[0], GONE if it.gone and s.on else e[1])
	for e in it.on:
		_set_xf(e[0], e[1] if s.on else GONE)
	for e in it.spin:
		var k: float = it.amt
		k = 1.0 - (1.0 - k) * (1.0 - k)
		_set_xf(e[0], (e[1] as Transform3D) * Transform3D(Basis(e[2], k * e[3]), Vector3.ZERO))
	for b: Batch in it.lamps:
		_lamp(b, "on" if s.on else "target")


func _sync_breakable(it: Dictionary) -> void:
	var b: Props.Breakable = it.o
	# ドリルで削られている間は震える（壁の横の向きに 2 cm）
	var shake := Transform3D.IDENTITY
	if b.progress > 0.0 and not b.broken:
		shake.origin.x = sin(_time * 90.0) * 0.02
	for e in it.body:
		_set_xf(e[0], GONE if b.broken else shake * (e[1] as Transform3D))
	for e in it.broken:
		_set_xf(e[0], e[1] if b.broken else GONE)


# ---------------------------------------------------------------- 灯の材質

func _lamp(b: Batch, state: String) -> void:
	var m := lamp_material(state)
	if b.node.material_override != m:
		b.node.material_override = m


## 灯の材質：on＝キットの琥珀、locked＝キットの赤い非常灯、off＝消えた琥珀のガラス、target＝撃つ球のまだ入っていない色
func lamp_material(state: String) -> Material:
	if _mats.has(state):
		return _mats[state]
	var mats: Dictionary = _kit.get("mats", {})
	var src: Material = mats.get("red" if state == "locked" else "amber")
	if src == null or String(src.get_meta("source", "")) == "electric":
		# 灯の無いキット・停電で消える町の琥珀は使わず、遺構の琥珀で（遺物の灯は町の電気に関係しない）
		src = RoomKit.load_kit("ruins_b1").get("mats", {}).get("red" if state == "locked" else "amber")
	if (state == "off" or state == "target") and src is ShaderMaterial:
		var dim: ShaderMaterial = src.duplicate()
		dim.set_shader_parameter("color", OFF_COLOR if state == "off" else TARGET_COLOR)
		dim.set_shader_parameter("emission_color", OFF_COLOR if state == "off" else TARGET_COLOR)
		dim.set_shader_parameter("emission_energy", OFF_ENERGY if state == "off" else TARGET_ENERGY)
		src = dim
	_mats[state] = src
	return src


## ここから下はテスト用：物 o の動かし方、置いた部品 [Batch, 番号] の今の変換、灯の今の状態（"on"・"off"・"locked"・"target"）
func item(o) -> Dictionary:
	for it in _items:
		if it.o == o:
			return it
	return {}


func shown(h: Array) -> Transform3D:
	return (h[0] as Batch).last[h[1]]


func lamp_state(o) -> String:
	var it := item(o)
	if it.is_empty() or it.lamps.is_empty():
		return ""
	var m: Material = (it.lamps[0] as Batch).node.material_override
	for k in _mats:
		if _mats[k] == m:
			return k
	return ""

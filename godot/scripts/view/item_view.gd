class_name ItemView
extends Node3D
## 手で触れる物の見た目：宝箱・セーブビーコン・レバー（端末の "part"）・置いてある物（loot）・敵が落とす物（pickup）。
## 部品は godot/assets/kit/props/（tools/blender/kit/props_items.py、絵 W2-07）。材質は部品に 1 つ（prop_item.gdshader）なので、
## 1 つの物は 1 回（宝箱は身と蓋で 2 回）で描ける。色は部屋のキットで変わらない。
## どの部品にするかは種類と中身から決める。部屋の JSON の "part" で替えられる。部品が無いときは前の簡単な形で描く（docs/design/42 の 3 章）。
## 見た目だけ：ゲームの中身（GameSim）は読むだけで変えない。

const PATH := "res://assets/kit/%s.glb"
const SHADER := preload("res://assets/shaders/prop_item.gdshader")
const DETAIL := "res://assets/kit/grime/masks.png"
const AMBER := Color("#ffb23e")

const CHEST_BODY := "props/chest_body"
const CHEST_LID := "props/chest_lid"
## 蓋の開いた角度と、開くときに蝶番が動く量（奥行きの内側へ・上へ）。蓋を後ろへ倒すと、箱の後ろの壁・台に入る（r15）ので、
## 絵の横からの図のように腕で持ち上げながら倒し、開いた蓋の背が箱の後ろの面（当たり判定）より外へ出ないようにする
const LID_OPEN := 1.745
const LID_IN := 0.3
const LID_UP := 0.05
const LID_REST := Vector3(0, 0.55, -0.4)
## 開いた箱の中の明るさ：開いた瞬間 → 開けたあと
const CHEST_FLASH := 2.6
const CHEST_REST := 0.7

const BEACON := "props/beacon"
## ビーコンの目の明るさ：使う前（待機）→ 使ったあと（起動。フラグ beacon.<id>）
const BEACON_IDLE := 0.35
const BEACON_ON := 1.1

const LEVER := "props/lever_stand"
const LEVER_ARM := "props/lever_arm"
const LEVER_PIVOT := Vector3(0, 0.6, 0.16)
## 腕の傾き（前へ）：上がっている → 倒した（部屋の JSON の端末の "used" の条件が真）
const LEVER_UP := 0.25
const LEVER_DOWN := PI - 0.25

## 置いてある物（loot）の部品：遺物・品は id から。ほかは中身の種類から（loot_part）
const RELICS := {"relic.old_gear": "props/relic_gear", "relic.big_gear": "props/relic_gear",
	"relic.rusty_valve": "props/relic_valve", "relic.valve_ring": "props/relic_valve", "relic.pipe_gauge": "props/relic_gauge"}
const ITEMS := {"quest.marble": "props/marble", "consumable.repair": "props/repair_s"}
## 敵が落とす物（pickup）の部品
const PICKUPS := {"cells": "props/cell_s", "energy": "props/energy", "repair": "props/repair_s"}
## 画面での大きさの倍率（部品は絵の寸法のまま。離れたカメラ・スマホで読めるように大きくする）
const SIZE := {"props/cell_s": 1.7, "props/energy": 2.0, "props/repair_s": 1.4, "props/cell_l": 1.5, "props/life_core": 2.0,
	"props/marble": 2.6, "props/relic_gear": 2.2, "props/relic_valve": 2.2, "props/relic_gauge": 2.0}
## 拾う物の自分の明るさ（暗い部屋・夜でも形が読める）
const SELF_LIT := 0.35
## 置いてある物の真ん中の高さ・上下の揺れ・回る速さ（遺物の光の輪 Fx._loot_idle と同じ高さ）
## 拾う物の琥珀の明るさ（1 を超えると画面の色の決まりで白く飛び、琥珀に見えない）
const BRIGHT_GLOW := 0.85
const LOOT_Y := 0.6
const LOOT_BOB := 0.08
const LOOT_SPIN := 0.9
## 敵が落とす物：GameSim の位置は床の 0.2 m 上。底が床に入らない高さ（床の 2〜12 cm 上）で上下に揺れる
const PICKUP_Y := -0.13
const PICKUP_BOB := 0.05
const PICKUP_SPIN := 3.0

var _base: ShaderMaterial
var _bright: ShaderMaterial
var _meshes := {}
var _time := 0.0
var _chests := {}   # id → { lid, amt, light, mat }
var _beacons := {}  # id → { mat, k }
var _levers := {}   # id → { arm, used, k }
var _loot := {}     # Loot → { node, y }
var _pickups := {}  # Pickup → MeshInstance3D


## 部品の形（材質は付けない）。無ければ null
func mesh(part: String) -> Mesh:
	if not _meshes.has(part):
		_meshes[part] = null
		var path := PATH % part
		if part != "" and ResourceLoader.exists(path):
			var scene: PackedScene = load(path)
			var root := scene.instantiate()
			for n in root.find_children("*", "MeshInstance3D", true, false):
				_meshes[part] = (n as MeshInstance3D).mesh
				break
			root.free()
	return _meshes[part]


## 部品の材質。状態（光り方）を持つ物は own = true で自分の写しを使う
func material(own := false) -> ShaderMaterial:
	if _base == null:
		_base = ShaderMaterial.new()
		_base.shader = SHADER
		_base.set_shader_parameter("detail_tex", load(DETAIL))
	return _base.duplicate() if own else _base


## 拾う物の材質（自分の明るさつき。みんなで 1 つ）
func bright() -> ShaderMaterial:
	if _bright == null:
		_bright = material(true)
		_bright.set_shader_parameter("self_lit", SELF_LIT)
		_bright.set_shader_parameter("glow", BRIGHT_GLOW)
	return _bright


func add_part(parent: Node3D, part: String, mat: Material, pos := Vector3.ZERO, yaw := 0.0) -> MeshInstance3D:
	var mi := MeshKit.add(parent, mesh(part), mat, pos, Vector3(0, yaw, 0))
	mi.name = part.get_file()
	return mi


func build(game: GameSim) -> void:
	# 部屋の JSON の "part"（部品を替える）・"used"（レバーが倒れている条件）・"hide"（描かない）
	var defs := {}
	for p in game.room.get("props", []):
		if p.has("id") and game.prop_on(p):
			defs[String(p.id)] = p
	for c in game.chests:
		_add_chest(c)
	for b in game.beacons:
		_add_beacon(b)
	for t in game.terminals:
		var d: Dictionary = defs.get(t.id, {})
		if not d.get("hide", false):
			_add_terminal(game, t, d)
	for lt in game.loot:
		_add_loot(lt, String(defs.get(lt.id, {}).get("part", "")))


func sync(game: GameSim, dt: float) -> void:
	_time += dt
	for c in game.chests:
		_sync_chest(c, dt)
	for b in game.beacons:
		_sync_beacon(b, dt)
	for id in _levers:
		_sync_lever(game, _levers[id], dt)
	for lt in _loot:
		var v: Dictionary = _loot[lt]
		v.node.visible = not lt.taken
		if not lt.taken:
			v.node.position = lt.pos + Vector3(0, v.y + sin(_time * 3.0) * LOOT_BOB, 0)
			v.node.rotation.y = _time * LOOT_SPIN
	_sync_pickups(game)


# ---------------------------------------------------------------- 宝箱

func _add_chest(c) -> void:
	var root := Node3D.new()
	root.position = c.pos
	root.rotation.y = c.yaw
	add_child(root)
	var v := {"amt": 1.0 if c.opened else 0.0}
	if mesh(CHEST_BODY) != null and mesh(CHEST_LID) != null:
		v.mat = material(true)
		v.mat.set_shader_parameter("glow", CHEST_REST)
		add_part(root, CHEST_BODY, v.mat)
		v.lid = add_part(root, CHEST_LID, v.mat)
	else:
		MeshKit.add(root, MeshKit.box(Vector3(1.2, 0.55, 0.8)), MeshKit.mat(Color("#e9e3d6"), 0.35), Vector3(0, 0.275, 0))
		MeshKit.add(root, MeshKit.box(Vector3(1.22, 0.08, 0.82)), MeshKit.mat(Color("#b08a4a"), 0.4, 0.6), Vector3(0, 0.45, 0))
		v.lid = Node3D.new()
		root.add_child(v.lid)
		MeshKit.add(v.lid, MeshKit.box(Vector3(1.2, 0.22, 0.8)), MeshKit.mat(Color("#d9d2c3"), 0.35), Vector3(0, 0.11, 0.4))
	var light := OmniLight3D.new()
	light.light_color = AMBER
	light.light_energy = 0.0 if c.opened else 1.5
	light.omni_range = 3.0
	light.position.y = 1.0
	root.add_child(light)
	v.light = light
	v.lid.transform = lid_pose(v.amt)
	_chests[c.id] = v


## 蓋の姿勢（t：0 閉じている〜1 開いている）。箱の座標
static func lid_pose(t: float) -> Transform3D:
	var a := LID_OPEN * t
	var s := sin(minf(a, PI * 0.5))
	return Transform3D(Basis(Vector3.RIGHT, -a), LID_REST + Vector3(0, LID_UP * s, LID_IN * s))


func _sync_chest(c, dt: float) -> void:
	var v: Dictionary = _chests.get(c.id, {})
	if v.is_empty() or not c.opened:
		return
	if v.amt < 1.0:
		if v.amt == 0.0 and v.has("mat"):
			v.flash = CHEST_FLASH
		v.amt = minf(1.0, v.amt + (1.0 - v.amt) * minf(1.0, dt * 8.0) + dt * 0.05)
		v.lid.transform = lid_pose(v.amt)
	if v.has("flash"):
		v.flash = maxf(CHEST_REST, v.flash - dt * 1.2)
		v.mat.set_shader_parameter("glow", v.flash)
		if v.flash <= CHEST_REST:
			v.erase("flash")
	if v.light.light_energy > 0.0:
		v.light.light_energy = maxf(0.0, v.light.light_energy - dt * 2.0)


# ---------------------------------------------------------------- セーブビーコン

func _add_beacon(b) -> void:
	if mesh(BEACON) == null:
		MeshKit.add(self, MeshKit.cyl(0.5, 0.7, 0.4), MeshKit.mat(Color("#e9e3d6"), 0.35), b.pos + Vector3(0, 0.2, 0))
		return
	var v := {"mat": material(true), "k": 1.0 if b.activated else 0.0}
	add_part(self, BEACON, v.mat, b.pos)
	_beacon_glow(v)
	_beacons[b.id] = v


func _sync_beacon(b, dt: float) -> void:
	var v: Dictionary = _beacons.get(b.id, {})
	if v.is_empty():
		return
	v.k = U.approach(v.k, 1.0 if b.activated else 0.0, dt * 1.5)
	_beacon_glow(v)


## 目・溝・かけらの線の明るさ。待機はほの暗く、起動したらゆっくり脈打つ
func _beacon_glow(v: Dictionary) -> void:
	v.mat.set_shader_parameter("glow", lerpf(BEACON_IDLE, BEACON_ON * (0.92 + 0.08 * sin(_time * 2.0)), v.k))


# ---------------------------------------------------------------- 端末（レバー）

## 端末："part" が "props/lever_stand" なら台と動く腕、ほかの部品ならそれを置く。"part" が無ければ前の箱と光る画面
func _add_terminal(game: GameSim, t, def: Dictionary) -> void:
	var part := String(def.get("part", ""))
	var yaw := float(def.get("yaw", 0.0)) * U.DEG
	if part == LEVER and mesh(LEVER) != null and mesh(LEVER_ARM) != null:
		var root := Node3D.new()
		root.position = t.pos
		root.rotation.y = yaw
		add_child(root)
		var v := {"mat": material(true), "used": def.get("used", false)}
		add_part(root, LEVER, v.mat)
		v.arm = add_part(root, LEVER_ARM, v.mat, LEVER_PIVOT)
		v.k = 1.0 if _lever_used(game, v) else 0.0
		_levers[t.id] = v
		_lever_pose(v)
		return
	var other: Mesh = RoomKit.part_mesh(part, RoomKit.load_kit(String(game.room.get("kit", "")))) if part != "" else null
	if other != null:
		var mi := MeshInstance3D.new()
		mi.mesh = other
		mi.position = t.pos
		mi.rotation.y = yaw
		add_child(mi)
		return
	MeshKit.add(self, MeshKit.box(Vector3(0.8, 1.2, 0.6)), MeshKit.mat(Color("#8c8478"), 0.4, 0.5), t.pos + Vector3(0, 0.6, 0))
	MeshKit.add(self, MeshKit.box(Vector3(0.6, 0.4, 0.05)), MeshKit.glow(AMBER, 2.0), t.pos + Vector3(0, 1.0, 0.3))


## 倒してあるか（"used" の条件。42 章 4 の書き方。無ければいつも上がったまま）
func _lever_used(game: GameSim, v: Dictionary) -> bool:
	return not (v.used is bool) and Cond.eval(v.used, game)


func _sync_lever(game: GameSim, v: Dictionary, dt: float) -> void:
	v.k = U.approach(v.k, 1.0 if _lever_used(game, v) else 0.0, dt * 2.5)
	_lever_pose(v)


## 腕の傾き（引き始めはゆっくり、倒れきる所で速い）と灯：引く前はゆっくり明滅（まだ触れる印）、引いたあとは明るく点いたまま
func _lever_pose(v: Dictionary) -> void:
	v.arm.rotation.x = lerpf(LEVER_UP, LEVER_DOWN, v.k * v.k)
	v.mat.set_shader_parameter("glow", lerpf(0.65 + 0.3 * sin(_time * 3.0), 1.1, v.k))


# ---------------------------------------------------------------- 拾う物

## 置いてある物の中身 → 部品（遺物・大事な物を、一緒に入っているセルより先に見る）。決まっていない物は ""（光の玉）
static func loot_part(contents: Dictionary) -> String:
	if contents.get("lifecore", false):
		return "props/life_core"
	for r in contents.get("relics", []):
		return RELICS.get(r, "")
	for it in [contents.get("item", "")] + contents.get("items", []):
		if it != "":
			return ITEMS.get(it, "")
	if contents.has("cells"):
		return "props/cell_l"
	return "props/repair_s" if contents.has("heals") else ""


func _add_loot(lt, part: String) -> void:
	if part == "":
		part = loot_part(lt.contents)
	var m := mesh(part)
	var v := {"y": LOOT_Y}
	if m == null:
		v.node = MeshKit.add(self, MeshKit.sphere(0.22, 6), MeshKit.glow(Color("#ffd27a"), 2.5))
	else:
		var s := float(SIZE.get(part, 1.0))
		v.node = add_part(self, part, bright())
		v.node.scale = Vector3.ONE * s
		v.y = LOOT_Y - (m.get_aabb().position.y + m.get_aabb().size.y * 0.5) * s
	v.node.position = lt.pos + Vector3(0, v.y, 0)
	v.node.visible = not lt.taken
	_loot[lt] = v


func _sync_pickups(game: GameSim) -> void:
	var alive := {}
	for k in game.pickups:
		alive[k] = true
		var m: MeshInstance3D = _pickups.get(k)
		if m == null:
			m = _add_pickup(k.kind)
			_pickups[k] = m
		m.position = k.pos + Vector3(0, (PICKUP_Y if m.has_meta("part") else 0.0) + sin(_time * 4.0 + k.age) * PICKUP_BOB, 0)
		m.rotation.y = _time * PICKUP_SPIN
	for k in _pickups.keys():
		if not alive.has(k):
			_pickups[k].queue_free()
			_pickups.erase(k)


func _add_pickup(kind: String) -> MeshInstance3D:
	var part := String(PICKUPS.get(kind, "props/repair_s"))
	if mesh(part) != null:
		var mi := add_part(self, part, bright())
		mi.scale = Vector3.ONE * float(SIZE.get(part, 1.0))
		mi.set_meta("part", part)
		return mi
	var color := Color("#ffcf3a") if kind == "cells" else (Color("#5ad1ff") if kind == "energy" else Color("#7dff8a"))
	return MeshKit.add(self, MeshKit.sphere(0.12 if kind == "cells" else 0.18, 4), MeshKit.glow(color, 2.0))

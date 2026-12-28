class_name Phys
extends Node3D
## 物理の包み。ゲームの中身が物理エンジンの細部を知らなくて済むようにする。
## キャラクターは CharacterBody3D を body_test_motion（move_and_collide と同じ確かめ）で少しずつ動かし、
## three.js 版（Rapier のキャラクターコントローラー）と同じ規則を再現する：
## - 段差の自動乗り越え（0.35m）と地面への吸着（0.3m）は、接地中だけ有効。乗り越えは、壁とみなす向きの面のほか、
##   体の丸い底が低い段の角に当たったときも試す。上がる高さは、下ろして当たった段の上の面か角で測り、
##   動かし始めた足元（床に沿って動いた分は含める）から数える。横の壁にふさがれたら、壁に沿う向きで確かめ直す
## - 空中では、カプセルの丸い底が段の角に乗り上げて押し上げられる分を打ち消す。向かい合う 2 つの面に同時に当たったら（狭い角、縁の角と壁の間）、
##   2 つの面が交わる線に沿って動かす。落ちながら縁へ押し込んだら、あと少しで乗る縁には乗せ、そうでなければ縁から落とす（LEDGE_MOUNT）
## - 45 度までの坂は床として扱う
## - 縁の角と壁（家具と壁のすき間など）の間に体の丸い底がはさまり、下へも横へも落ちられない体は、立っている（接地）とみなす（wedged）
## - すでに重なっているキャラクターの体（突進中の突撃型が止まった所など）は、その動きの当たりにも押し出しにも数えない。
##   代わりに、重なりの外へ 1 刻み OVERLAP_PUSH まで押し離し（地形の壁で止まる動き。下へは押さない）、重なりを深める向きの動きは消す。
##   前は物理エンジンのめり込みの戻しが、壁・床を確かめずに体を押し出し、薄い壁の面を越えて床の中へ入れた（中が空の箱なので出られない）
## - 地形に触れたまま動いて「当たらない」と出た動きは、少し細い体でもう一度確かめる（_pass_check）

const TERRAIN := 1
const PLAYER := 2
const ENEMY := 4
const BREAKABLE := 8
## 体だけを止める地形（部屋の形の "cam": false。細い柱・露店の屋根の上をふさぐ箱など）。キャラクターの体は止めるが、
## カメラの壁よけ・弾・照準の線は通す（細い柱が後ろを横切るたびにカメラが前へ跳ねないように）。
## キャラクターを動かすときは TERRAIN を含むマスクに自動で足す（create_character・move_character）。足元の確かめは Player._ground_below
const PROP := 16

const STEP_HEIGHT := 0.35
const SNAP := 0.3
const FLOOR_MIN_Y := 0.7071  # cos(45°)
## 空中で当たった床の面がこれより傾いていたら（縁の角）、面に沿って滑らせる（move_character）
const EDGE_FLAT := 0.995
## 空中で落ちながら縁の角へ押し込んだとき、当たった面がこれより平らなら縁へ乗せ（ハルで縁から 4.5 cm 下まで）、急なら縁から落とす
const LEDGE_MOUNT := 0.87
const MARGIN := 0.02
## 重なったキャラクターの体を 1 刻みに押し離す量（m）
const OVERLAP_PUSH := 0.08
## これより深く重なったキャラクターの体を「重なっている」とみなす（触れているだけの体は、ふつうに当たって止める）
const OVERLAP_MIN := 0.0
## 動きの二度目の確かめ（_pass_check）で、体を細くする量（m）。これより深くは地形に入らない
const SLIM := 0.015

## はさまったかの確かめ（wedged）：下へ WEDGE_PROBE だけ落としてみて、動いた量が WEDGE_FREE（m）より小さければはさまっている。
## 縁に立っていられる限り（縁から 4 cm、Player.GROUND_EDGE）の傾きでは、この確かめで約 6 mm 動く。それより緩い傾きの線に沿うだけなら、立てる
const WEDGE_PROBE := 0.05
const WEDGE_FREE := 0.005
## held で止まった所からこれだけ離れるまでは、立っていることにする（m）。食い込んだ体のめり込みの戻し（SLIM まで）で揺れる分より大きくする
const HELD_RANGE := 0.03
## held の確かめ（_settled）で、これより下がる体は落ちている（m）
const HELD_DROP := 0.01
## _advance の返り値
const HIT_FLOOR := 1
const HIT_UP := 2
const HIT_BETWEEN := 4

## 二度目の確かめに使う細い体（元の半径・高さごと）
var _slim := {}


func _static_body(layer: int) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = layer
	b.collision_mask = 0
	add_child(b)
	return b


func add_trimesh(faces: PackedVector3Array, layer: int = TERRAIN) -> StaticBody3D:
	var b := _static_body(layer)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	b.add_child(cs)
	return b


func add_box(center: Vector3, half: Vector3, layer: int = TERRAIN, yaw: float = 0.0) -> StaticBody3D:
	var b := _static_body(layer)
	b.position = center
	b.rotation.y = yaw
	var shape := BoxShape3D.new()
	shape.size = half * 2.0
	var cs := CollisionShape3D.new()
	cs.shape = shape
	b.add_child(cs)
	return b


func remove(body: Node) -> void:
	if body == null or not is_instance_valid(body):
		return
	(body as CollisionObject3D).collision_layer = 0
	remove_child(body)
	body.queue_free()


func set_owner_of(body: Node, obj: Object) -> void:
	body.set_meta("owner", obj)


## キャラクター（カプセル）を作る。位置はカプセルの足元
func create_character(feet: Vector3, radius: float, height: float, layer: int, mask: int) -> CharacterBody3D:
	var b := CharacterBody3D.new()
	b.collision_layer = layer
	b.collision_mask = body_mask(mask)
	b.safe_margin = 0.001
	var shape := CapsuleShape3D.new()
	shape.radius = radius
	shape.height = height
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = height * 0.5
	b.add_child(cs)
	add_child(b)
	b.position = feet
	return b


## キャラクターの体のマスク：地形（TERRAIN）を含むなら、体だけを止める地形（PROP）も足す
static func body_mask(mask: int) -> int:
	return mask | PROP if mask & TERRAIN else mask


func feet_of(body: CharacterBody3D) -> Vector3:
	return body.position


func set_feet(body: CharacterBody3D, feet: Vector3) -> void:
	body.position = feet


## キャラクターを動かす。返り値：{ moved: 実際に動いた量, grounded: 接地しているか, held: 速く落ちているのに何かに載って止まっているか }
func move_character(body: CharacterBody3D, delta: Vector3, mask: int, on_ground: bool = true) -> Dictionary:
	body.collision_mask = body_mask(mask)
	var start := body.position
	# すでに重なっているキャラクターの体：この動きでは数えず、押し離す（ヘッダーの説明）
	var excl: Array[RID] = []
	var push := Vector3.ZERO
	for ov in _overlaps(body, mask & (PLAYER | ENEMY)):
		excl.append(ov.rid)
		var n: Vector3 = ov.normal
		push += n * minf(OVERLAP_PUSH, ov.depth)
		if delta.dot(n) < 0.0:
			delta -= n * delta.dot(n)
	if push != Vector3.ZERO:
		push.y = maxf(push.y, 0.0)
		if push.length() > OVERLAP_PUSH:
			push = push.normalized() * OVERLAP_PUSH
		_move(body, push, excl)
	var still := _still(delta, on_ground)
	var touched := _advance(body, delta, excl, on_ground)
	var hit_floor := (touched & HIT_FLOOR) != 0
	# 地面への吸着（接地中だけ）
	if on_ground:
		var down := _move(body, Vector3(0, -SNAP, 0), excl, true, still, true)
		if down != null and down.normal.y >= FLOOR_MIN_Y:
			body.position += down.travel
			hit_floor = true
	var grounded := hit_floor
	if not grounded:
		var probe := _move(body, Vector3(0, -0.03, 0), excl, true)
		grounded = probe != null and probe.normal.y >= FLOOR_MIN_Y and delta.y <= 0.01
	if not grounded and delta.y <= 0.01 and body.position.y > start.y - WEDGE_FREE and (touched & HIT_UP) != 0:
		grounded = _wedged(body, excl)
	# 落ちているはずなのに、この刻みでほとんど動かなかった（すき間に少し食い込んだ体、壁へ押し付けたままの体）。
	# 食い込んだ体では、当たった面が角でなく箱の横の面と出るので、面の向きは見ない（2 つの壁の間の宙では、交わる線に沿って落ちるので止まらない）
	# 縁の角と壁の間でなければ、横へ押さなくても下がらないことも確かめる。壁の無い縁へ押し込んでいるだけの体は数えない（数えると、届かない高さの箱の縁から跳び直せた）
	var held := not on_ground and delta.y <= -WEDGE_PROBE and body.position.distance_to(start) < WEDGE_FREE \
			and ((touched & HIT_BETWEEN) != 0 or _settled(body, excl))
	return {"moved": body.position - start, "grounded": grounded, "held": held}


## 横へ動かない刻みで、接地して立っているだけか、足場に真上へ運ばれるとき：めり込みの戻しの横ずれを打ち消す（_move の説明）
func _still(delta: Vector3, on_ground: bool) -> bool:
	return (on_ground or delta.y > 0.0) and Vector2(delta.x, delta.z).length() < 1e-5


## 体を delta だけ動かす。壁・縁に当たったら沿わせ、段を乗り越える（吸着はしない）。
## 返り値：当たった面（HIT_FLOOR：床とみなす面か、乗り越えた段。HIT_UP：上を向いた面・角。HIT_BETWEEN：向かい合う 2 つの面の間）
func _advance(body: CharacterBody3D, delta: Vector3, excl: Array[RID], on_ground: bool) -> int:
	var motion := delta
	var still := _still(delta, on_ground)
	var touched := 0
	# 段の高さを数える元の足元。初めの量と、床に沿って滑らせた分で動いた所を足元とする（ほかの動きでは下がった分だけ数える）。
	# 段の角に沿って押し上げられた分は含めない（前は押し上げられた所から数えたので、大きな体・速い動きでは 0.36 m を超える段も上れた）
	var base_y := body.position.y
	var along_floor := true
	var last_face := Vector3.ZERO
	var mount := false
	for i in 4:
		if motion.length_squared() < 1e-10:
			break
		var col := _move(body, motion, excl, false, still or (not on_ground and (body.collision_layer & PLAYER) != 0), on_ground)
		base_y = body.position.y if along_floor else minf(base_y, body.position.y)
		if col == null:
			break
		var n := col.normal
		var rem := col.remainder
		along_floor = n.y >= FLOOR_MIN_Y
		var corner := false
		if n.y > 0.1:
			touched |= HIT_UP
		if n.y >= FLOOR_MIN_Y:
			touched |= HIT_FLOOR
		elif on_ground and (absf(n.y) < 0.3 or _rounded_edge(col, n)):
			if _try_step(body, rem, base_y, excl):
				touched |= HIT_FLOOR
				break
			# 上れなかった段（高すぎる・上がふさがっている）の角や上向きの面：体を押し上げない（下の空中と同じ）。
			# 前は接地中に角へ当たり続けると、体の丸い底が刻みごとに少しずつ角の上へ押し上がり、
			# 大きな体（物理の体の半径 0.45 m 以上：歩哨型・盾型・突撃型）では 0.36 m を超える段も上った
			corner = n.y > 0.0
		var slid := rem.slide(n)
		if n.y >= FLOOR_MIN_Y and delta.y <= 0.0 and (on_ground or n.y > EDGE_FLAT):
			# 床に当たったら、残りは水平にだけ進める（坂で滑り落ちないように）。
			# 空中で傾いた面に当たったとき（体の丸い底が段・箱の縁の角に載った）は、面に沿って滑らせて縁から落とす。
			# 前は真下に床の無いまま縁の上で止まり、接地しない（跳べない）まま宙に浮いて見えた（箱の縁・溝の縁・壁ぎわの灯の上）
			slid = Vector3(rem.x, 0.0, rem.z).slide(n)
		if not on_ground and delta.y < 0.0 and n.y > 0.1 and n.y <= EDGE_FLAT and slid.y > 0.0:
			# 落ちながら縁の角へ押し込んでいる（上へ逃げる向き）。前は上へ逃げる分を打ち消した残りがまた角へ向かい、
			# 落ちる速さが押し込む速さに勝つまで、縁に張りついて宙に止まった（最大 0.8 秒。跳べる高さぎりぎりの箱へ跳んだとき）
			mount = mount or n.y >= LEDGE_MOUNT
			if not mount:
				# 押し込む分は壁と同じに捨て、落ちる分だけを面に沿わせて縁から落とす
				var into := Vector3(n.x, 0.0, n.z).normalized()
				var side := Vector3(rem.x, 0.0, rem.z)
				side -= into * minf(side.dot(into), 0.0)
				rem = Vector3(side.x, minf(rem.y, 0.0), side.z)
				slid = rem.slide(n)
		if (not on_ground or corner) and not mount:
			# 空中：段の角で上へ押し上げられる分を打ち消す（あと少しで乗る縁は、そのまま上へ沿わせて乗せる）
			slid.y = minf(slid.y, maxf(delta.y, 0.0))
		if not on_ground and n.y <= EDGE_FLAT:
			# 空中で 2 つの面（壁と壁、縁の角と壁）にはまった：面に沿わせた動きが前の面へまた向かうなら、2 つの面が交わる線の向きだけを残す。
			# 前は 45 度に開いた角へ押し込むと、2 つの壁の間で向きを変えるだけで 4 回の確かめを使い切り、
			# 落ちる分が進まずに宙で止まったまま落ちる速さだけが増えた（隠し部屋 r14 の角で 11〜14 刻み。宝箱の角と壁の間では 41 刻み）
			# 向かい合う面（法線の内積が負）だけ。向かい合わない 2 つの面では、向きを変えるだけで進める。体の丸い底がまっすぐな縁の角に続けて当たると、
			# ほとんど同じ向きの 2 つの面になり、線の向きだけを残すと上がる分まで消えた（高さ 1.8〜2.1 m の箱へ跳ぶと、縁で頭をぶつけたように止まって落ちた）
			if last_face != Vector3.ZERO and last_face.dot(n) < 0.0 and slid.dot(last_face) < -1e-5:
				touched |= HIT_BETWEEN
				var crease := last_face.cross(n)
				if crease.length() > 1e-3:
					crease = crease.normalized()
					slid = crease * rem.dot(crease)
					if slid.y > 0.0 and delta.y < 0.0 and not mount:
						# 横へ押し込む分のほうが勝って上へ向かう：落ちる分だけにする
						slid = crease * (minf(rem.y, 0.0) * crease.y)
					if not mount:
						slid.y = minf(slid.y, maxf(delta.y, 0.0))
			last_face = n
		motion = slid
	return touched


## はさまって落ちられないか：足元に真下の床が無くても、縁の角と壁などに支えられて、下へも横へも動けない体（mask は動くときと同じ）。
## 体の底が当たったのに床とみなせない所で、ハルが立っていることにするか（Player）を決める
func wedged(body: CharacterBody3D, mask: int) -> bool:
	body.collision_mask = body_mask(mask)
	var excl: Array[RID] = []
	for ov in _overlaps(body, mask & (PLAYER | ENEMY)):
		excl.append(ov.rid)
	return _wedged(body, excl)


## 空中の決まりで下へ少しだけ落としてみて、上を向いた面・角に当たったまま WEDGE_FREE も動かなければ、はさまっている（体は元の所へ戻す）。
## 前は、体より狭いすき間（ギルドの受付の台と壁の間 0.4 m、r05 の箱と柱の間 0.6 m）へ落ちると、接地しないまま宙に浮き続け、
## 跳べず、落ちる動作のまま、落ちる速さだけが増えた
func _wedged(body: CharacterBody3D, excl: Array[RID]) -> bool:
	var at := body.global_transform
	var touched := _advance(body, Vector3(0.0, -WEDGE_PROBE, 0.0), excl, false)
	var moved := body.position.distance_to(at.origin)
	body.global_transform = at
	return (touched & HIT_UP) != 0 and moved < WEDGE_FREE


## 横へ押さずに落としても（WEDGE_PROBE を 3 度）、ほとんど下がらないか（体は元の所へ戻す）
func _settled(body: CharacterBody3D, excl: Array[RID]) -> bool:
	var at := body.global_transform
	for i in 3:
		_advance(body, Vector3(0.0, -WEDGE_PROBE, 0.0), excl, false)
	var drop := at.origin.y - body.position.y
	body.global_transform = at
	return drop < HELD_DROP


## 体を motion だけ水平に動かす道をふさぐ壁の、水平の向き（単位ベクトル）。ふさがっていなければ ZERO。歩いて越えられる段（STEP_HEIGHT）は数えない
func wall_ahead(body: CharacterBody3D, motion: Vector3, mask: int) -> Vector3:
	body.collision_mask = body_mask(mask)
	var r := _test(body, body.global_transform.translated(Vector3(0, STEP_HEIGHT, 0)), motion, [])
	if r == null:
		return Vector3.ZERO
	var n := r.get_collision_normal()
	return Vector3(n.x, 0.0, n.z).normalized()


## 動きの確かめ（物理エンジンの body_test_motion）。exclude の体は、当たりにも、めり込みの戻し（押し出し）にも数えない。
## 当たったら結果を、当たらなければ null を返す（move_and_collide・test_move と同じ余白 0.001）
func _test(body: CharacterBody3D, from: Transform3D, motion: Vector3, exclude: Array[RID], r: PhysicsTestMotionResult3D = null) -> PhysicsTestMotionResult3D:
	var p := PhysicsTestMotionParameters3D.new()
	p.from = from
	p.motion = motion
	p.margin = 0.001
	p.exclude_bodies = exclude
	if r == null:
		r = PhysicsTestMotionResult3D.new()
	return r if PhysicsServer3D.body_test_motion(body.get_rid(), p, r) else null


## 動かしたときの当たり（_move）：当たった面の向き・残りの動き・当たった物
class Hit:
	var normal: Vector3
	var travel: Vector3
	var remainder: Vector3
	var collider: Object


## 体を motion だけ動かす（当たったら手前で止まる。move_and_collide と同じ。test_only なら動かさずに確かめるだけ）。
## 当たったら Hit を、当たらなければ null を返す。
## cancel_slide（空中のハルと、接地して横へ動いていない体）なら、move_and_collide と同じく、めり込みの戻しで動きの向きから横へずれた分が余白ほどしかなければ、
## 動きの向きへ戻す（Godot の PhysicsBody3D の「すべりの打ち消し」）。打ち消さないと、落ちて縁の角に触れた体が戻しで角の上に
## 押し上げられ続け、宙に止まった（オープニングの部屋の段の縁、中段の箱の縁：test_ch1_rooms_no_traps）。
## 接地して立っているだけの体も、坂・縁の角・細いレールに触れた面の戻しで刻みごとに横へずれ、入力なしで坂を約 4 cm/s 滑り下り、
## 縁の外 4 cm までの立っていられる所や動く足場の縁から落ちた（test_standing_never_creeps・test_lift_edge_keeps_riders）。
## 歩いている間と、空中の敵の体は打ち消さない：打ち消すと、落ちて壁の角に当たった体の壁からの戻しが消えて床・壁の中へ入り、
## そのまま少しずつ沈んだ（打ち上げた盾型が縦坑 r16 の隠れた壁ぎわの角で 0.16 m：test_overlap_never_pushes_into_corner）。
## walking（接地中）なら、床とみなす向きの戻し（足元の床・坂・縁の角から上へ）の、横の分だけを捨てる（壁からの戻しは残す）。
## 残すと、縁の外 4 cm までの所を縁に沿って歩くだけで少しずつ外へずれて落ちた（test_walking_along_edge_keeps_line）
func _move(body: CharacterBody3D, motion: Vector3, exclude: Array[RID], test_only := false, cancel_slide := false, walking := false) -> Hit:
	var r := PhysicsTestMotionResult3D.new()
	var from := body.global_transform
	var colliding := _test(body, from, motion, exclude, r) != null
	var travel := r.get_travel()
	var remainder := r.get_remainder()
	var mlen := motion.length()
	var precision := 0.001
	var cancel := cancel_slide
	if cancel and colliding:
		precision += mlen * (r.get_collision_unsafe_fraction() - r.get_collision_safe_fraction())
		if r.get_collision_depth() > 0.001 + precision:
			cancel = false
	if cancel:
		var mn := motion / mlen if mlen > 0.00001 else Vector3.ZERO
		var along := travel.dot(mn)
		if (travel - mn * along).length() < 0.001 + precision:
			travel = mn * along
			remainder = motion - travel
	elif walking:
		var rec := travel - (motion * r.get_collision_safe_fraction() if colliding else motion)
		if rec.y > 0.0 and rec.y >= rec.length() * FLOOR_MIN_Y:
			travel -= Vector3(rec.x, 0.0, rec.z)
	if not test_only and not colliding and mlen > 0.005 and not r.get_travel().is_equal_approx(motion):
		var through := _pass_check(body, from.translated(travel - motion), motion, exclude)
		if through != null:
			through.travel += travel - motion
			body.global_transform = from.translated(through.travel)
			return through
	if not test_only:
		body.global_transform = from.translated(travel)
	if not colliding:
		return null
	var h := Hit.new()
	h.normal = r.get_collision_normal()
	h.travel = travel
	h.remainder = remainder
	h.collider = r.get_collider()
	return h


## めり込みの戻しがあったのに「当たらない」と出た動きを、SLIM だけ細い体で確かめ直す。当たったら手前までの動き（Hit）を、当たらなければ null を返す。
## 物理エンジンは、狭い角などで戻しきれずに重なったまま残った地形を、その動きの当たりに数えない。部屋の床と壁は 1 つの網なので、
## 前は角の壁に触れた体が、その刻みだけ床も抜けた（落ちる速さの分：町の下段の門のわきで 0.14 m、r14 の角で 0.13 m。
## そのあと壁の中に 9 刻み残ることもあった）
func _pass_check(body: CharacterBody3D, at: Transform3D, motion: Vector3, exclude: Array[RID]) -> Hit:
	var cap := _capsule(body)
	if cap == null:
		return null
	# 細くできないほど小さい体（今のゲームには無い）は確かめない
	if cap.radius <= SLIM * 2.0:
		return null
	var key := Vector2(cap.radius, cap.height)
	if not _slim.has(key):
		var c := CapsuleShape3D.new()
		c.radius = cap.radius - SLIM
		c.height = cap.height - SLIM * 2.0
		_slim[key] = c
	var ex := exclude.duplicate()
	ex.append(body.get_rid())
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _slim[key]
	q.transform = Transform3D(Basis.IDENTITY, at.origin + Vector3(0, cap.height * 0.5, 0))
	q.motion = motion
	q.collision_mask = body.collision_mask
	q.exclude = ex
	var space := get_world_3d().direct_space_state
	var f := space.cast_motion(q)
	if f.is_empty() or f[1] >= 1.0:
		return null
	q.transform.origin += motion * f[1]
	q.motion = Vector3.ZERO
	var rest := space.get_rest_info(q)
	# 動き出しから当たりで、その面から離れる・沿う動きなら止めない。
	# 途中で当たったのに、返ってきたのが初めから重なっている横の面（床に当たったが、壁のほうが深い）でも、手前で止める。
	# その面に沿う残りの動きは呼び出し側の次の確かめに回り、そのたびにめり込みの戻しが体を面から出す
	if rest.is_empty() or (f[0] <= 0.0 and motion.dot(rest.normal) >= 0.0):
		return null
	var h := Hit.new()
	h.normal = rest.normal
	h.travel = motion * f[0]
	h.remainder = motion - h.travel
	h.collider = instance_from_id(rest.collider_id)
	return h


## 体（カプセル）が深さ OVERLAP_MIN より深く重なっている、layers のキャラクターの体。
## [{ rid, normal: 相手から離れる向き（単位ベクトル）, depth: 重なりの深さ }]。どちらも縦のカプセルとして測る。
## この刻みで動いて離れたのに、エンジンの中ではまだ重なっている体も、深さ 0 で返す
func _overlaps(body: CharacterBody3D, layers: int) -> Array:
	var out: Array = []
	if layers == 0:
		return out
	var cap := _capsule(body)
	if cap == null:
		return out
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.transform = Transform3D(Basis.IDENTITY, body.position + Vector3(0, cap.height * 0.5, 0))
	q.collision_mask = layers
	q.exclude = [body.get_rid()]
	for hit in get_world_3d().direct_space_state.intersect_shape(q, 8):
		var other := hit.collider as CharacterBody3D
		if other == null:
			continue
		var oc := _capsule(other)
		if oc == null:
			continue
		# 縦の線分（カプセルの芯）どうしの近い点
		var a0 := body.position.y + cap.radius
		var a1 := body.position.y + cap.height - cap.radius
		var b0 := other.position.y + oc.radius
		var b1 := other.position.y + oc.height - oc.radius
		var dy := 0.0
		if b0 > a1:
			dy = a1 - b0
		elif a0 > b1:
			dy = a0 - b1
		var d := Vector3(body.position.x - other.position.x, dy, body.position.z - other.position.z)
		var depth := cap.radius + oc.radius - d.length()
		if depth <= OVERLAP_MIN:
			# もう離れているのに、物理エンジンは重なっていると言う：エンジンの中のキャラクターの体は次の刻みまで前の場所にある
			# （この刻みで先に動いたハルの体など）。前の場所からの押し出しを受けないよう、押し離す量 0 で返す。
			# 触れているだけの体（場所が同じ）は返さず、ふつうに当たって止める。
			# 前は角にいる突撃型が、跳んで離れたハルの前の場所から押され、1 刻みだけ壁・床へ 7〜10 cm 入った
			var engine_at: Transform3D = PhysicsServer3D.body_get_state(other.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM)
			if engine_at.origin.distance_squared_to(other.position) < 1e-6:
				continue
			depth = 0.0
		# 中心がぴったり同じ（0.1 mm 以内）：横へ、2 つの体が反対の向きに離れる（id の順で決める）。
		# 上向きにすると、2 つとも同じだけ上がり続けて離れず、どこまでも上った
		var n := d.normalized() if d.length() > 1e-4 else (Vector3.RIGHT if body.get_instance_id() < other.get_instance_id() else Vector3.LEFT)
		out.append({"rid": other.get_rid(), "normal": n, "depth": depth})
	return out


func _capsule(body: CharacterBody3D) -> CapsuleShape3D:
	for c in body.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is CapsuleShape3D:
			return (c as CollisionShape3D).shape as CapsuleShape3D
	return null


## 体の丸い底が低い段（約 0.1〜0.25 m）の角に当たった：法線が上を向いているが床とみなすより傾いている（y が 0.3〜0.71）。
## 壁とみなす向き（y が 0.3 未満）と同じく、段差の自動乗り越えを試す。前はどちらにもならず、角に押し当てたまま止まった（N13、2026-11-05）。
## 45 度より急な坂も同じ向きになるが、乗り越えは下ろした先が床（45 度まで）のときだけ成功するので、急な坂は今までどおり上れない。
## 試すのは地形・壊せる物の角だけ（キャラクターの体の丸い頭・肩には乗らない）
func _rounded_edge(col: Hit, n: Vector3) -> bool:
	if n.y < 0.3 or n.y >= FLOOR_MIN_Y:
		return false
	var o := col.collider as CollisionObject3D
	return o != null and (o.collision_layer & (ENEMY | PLAYER)) == 0


## 段差の自動乗り越え：上へ持ち上げ、前へ進め、下ろして床に乗れたら成功。
## 上がる高さ（下ろして当たった段の上の面か角の高さ。base_y から数える）は STEP_HEIGHT（＋1 cm）まで
func _try_step(body: CharacterBody3D, rem: Vector3, base_y: float, excl: Array[RID]) -> bool:
	var fwd := Vector3(rem.x, 0.0, rem.z)
	if fwd.length() < 1e-4:
		return false
	# 少なくとも 0.2m は前へ進んで確かめる（小さな角で登らないように）
	var probe_fwd := fwd.normalized() * maxf(fwd.length(), 0.2)
	var t := body.global_transform
	# 持ち上げる高さ：ふつうは STEP_HEIGHT。上が低い天井でふさがれていたら、天井の手前まで（段がそれより低ければ上れる）。
	# 前は天井が足元から約 1.9 m より低いと、0.3 m の段でも持ち上げの確かめが失敗し、体が段の角に載って接地しないまま浮いてから上った
	var lift := STEP_HEIGHT
	var head := _test(body, t, Vector3(0, STEP_HEIGHT, 0), excl)
	if head != null:
		lift = head.get_travel().y - 0.002
		if lift < 0.05:
			return false
	var up := t.translated(Vector3(0, lift, 0))
	var side := _test(body, up, probe_fwd, excl)
	if side != null:
		# 前が横の壁（階段の手すり・壁ぎわ）でふさがれた：壁に沿う向きに変えて、もう一度だけ確かめる。
		# 前は、壁へ斜めに歩くと階段の 1 段目を上ったあと次の段の角に載ったまま確かめが壁に当たって失敗し、
		# 接地しないまま角の上で浮いては落ちるのを繰り返して、上りきれなかった（町の下段の階段を手すりへ斜めに）
		var nw := Vector3(side.get_collision_normal().x, 0.0, side.get_collision_normal().z)
		if nw.length() < 1e-3:
			return false
		fwd = fwd.slide(nw.normalized())
		if fwd.length() < 1e-4:
			return false
		probe_fwd = fwd.normalized() * maxf(fwd.length(), 0.2)
		if _test(body, up, probe_fwd, excl) != null:
			return false
	var ahead := up.translated(probe_fwd)
	var res := _test(body, ahead, Vector3(0, -lift - 0.05, 0), excl)
	if res == null:
		return false
	if res.get_collision_normal().y < FLOOR_MIN_Y:
		return false
	var landed := ahead.translated(res.get_travel())
	if landed.origin.y - t.origin.y < 0.02:
		return false
	# 段の高さは、下ろして当たった所で測る。前は足元の高さで測っていて、0.2m 先では体の丸い底が角の上に載って
	# 足元が角より低く出るので、0.38m ほどの段まで歩いて上れた
	if res.get_collision_point().y - base_y > STEP_HEIGHT + 0.01:
		return false
	# 実際には求められた分だけ前へ（確かめに使った 0.2m ではなく）進め、そこで下ろす。
	# 前は 0.2m 先の高さのまま置いたので、角の手前では体が角から浮き、次の刻みで角まで沈んで、上下に揺れた
	# （斜めにゆっくり当たると、浮いては沈むのを繰り返して上れなかった）
	var y := landed.origin.y
	if fwd.length() < probe_fwd.length() - 1e-4:
		var here := up.translated(fwd)
		var res2 := _test(body, here, Vector3(0, -lift - 0.05, 0), excl)
		if res2 != null:
			y = here.origin.y + res2.get_travel().y
	body.position = Vector3(t.origin.x + fwd.x, y, t.origin.z + fwd.z)
	if _test(body, body.global_transform, Vector3.ZERO, excl) != null:
		body.global_transform = t
		return false
	return true


## 球（中心 center、半径 radius）が mask の物に重なるか（会話のカメラ TalkCamera が、置き場所のまわりが空いているかを確かめる）。
## 物の中に丸ごと入った球は面に触れないので重ならないとみなされる（入ったかどうかは、外の点からの raycast で確かめる）
func sphere_hits(center: Vector3, radius: float, mask: int, exclude: Array[RID] = []) -> bool:
	var s := SphereShape3D.new()
	s.radius = radius
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = s
	q.transform = Transform3D(Basis.IDENTITY, center)
	q.collision_mask = mask
	q.exclude = exclude
	return not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


## レイキャスト。mask に含めたレイヤーだけに当たる。当たらなければ空の辞書
func raycast(origin: Vector3, dir: Vector3, max_dist: float, mask: int, exclude: Array[RID] = []) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * max_dist, mask, exclude)
	q.hit_from_inside = false
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {}
	var owner_obj: Object = null
	var col: Object = hit.collider
	if col != null and col.has_meta("owner"):
		owner_obj = col.get_meta("owner")
	return {
		"distance": origin.distance_to(hit.position),
		"point": hit.position,
		"normal": hit.normal,
		"owner": owner_obj,
	}

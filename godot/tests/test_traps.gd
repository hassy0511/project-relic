extends RefCounted
## 詰み（入れるのに出られない所）と宙づりの回帰テスト（2026-10-15、第 1 章の詰み探し）。
## 形だけの調べ（ReachScan）で第 1 章の全部屋を、そこにいるときの本筋の段階（ReachScan.CH1_STATES）ごとに調べる：
## - 目印・中継地点から行ける所は、どこからでも出口・目印・中継地点か、奈落（Player.KILL_Y より下。落ちると直前の足場へ戻る）へ行ける
## - 限界の跳び（段 1.8 m・溝 4.5 m／ダッシュ 7.0 m を越える）でしか出られない所が無い
## - 落ちて縁の角に体が載りそうな所（形の調べの宙づりの候補）に実際のゲームで体を置いても、立つか下へ落ちる（宙に止まらない）
## 実際に歩いて確かめる個別のテスト：家のベッドと壁、ギルドのバートンと受付台・掲示板の端末と板・2 つの受付台の間、
## 縦坑（r11）の上の足場の壁ぎわ、伝導路（r15）の宝箱と壁（どれも前は、歩いて下りると縁に引っかかって宙づりのまま出られなかった）

var h: TestHelpers
var _world: World

## 意図した「戻れない所」（今は無い）。"部屋|段階" → [[x0, z0, x1, z1], ...]：この範囲の詰みは許す
const ALLOW_STUCK := {}


func _init(helpers: TestHelpers) -> void:
	h = helpers


## 部屋を段階のフラグで読み込む。トリガーは走らせない、敵は消す。keep_exits でなければ出口も消す（歩いて確かめる間に部屋を移らない）
func _game(room: String, flags: Array, keep_exits := false) -> GameSim:
	if _world == null:
		_world = World.load_manifest("res://content/world.json")
	var g := GameSim.new()
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.size = Vector2i(2, 2)
	h.tree.root.add_child(vp)
	vp.add_child(g)
	g.setup({"world": _world, "tuning": TestHelpers.default_tuning(), "seed": 1})
	for f in flags:
		g.set_flag(f)
	g.load_room(room)
	g.god_mode = true
	for t in g.triggers:
		t.fired = true
	if not keep_exits:
		g.exits = []
	for e in g.enemies.duplicate():
		e.alive = false
		g.phys.remove(e.body)
	g.enemies = []
	return g


func _allowed(key: String, p: Vector3) -> bool:
	for b in ALLOW_STUCK.get(key, []):
		if p.x >= b[0] and p.x <= b[2] and p.z >= b[1] and p.z <= b[3]:
			return true
	return false


## 位置 p に体を置いて 0.5 秒：立つか、下へ落ちる（縁の角に載って宙に止まらない）
func _settles(g: GameSim, p: Vector3) -> Dictionary:
	g.player.teleport(p + Vector3(0, 0.05, 0), 0.0)
	await h.run(g, 30, {})
	var q: Vector3 = g.player.pos
	return {"ok": g.player.grounded or q.y < p.y - 0.3, "pos": q}


## 第 1 章の全部屋：行ける所から必ず戻れる（形の調べ）。宙づりの候補は、実際に体を置いて確かめる
func test_ch1_rooms_no_traps() -> void:
	var rooms := 0
	var hang_checked := 0
	for room in ReachScan.CH1_STATES:
		for st in ReachScan.CH1_STATES[room]:
			var g := _game(room, ReachScan.CH1_STATES[room][st], true)
			await h.settle()
			var scan := ReachScan.new(g, {"dash": g.has_ability("dash")})
			var res := scan.run()
			g.exits = []
			rooms += 1
			var key := "%s|%s" % [room, st]
			for s in res.stuck:
				if not _allowed(key, s.pos):
					h.expect(false, "%s：行けるのに出口・目印へ戻れない所がある（高さ %.2f〜%.2f、x %.1f〜%.1f、z %.1f〜%.1f、%d 点。道：%s）" % [key, s.y0, s.y1,
						s.box[0], s.box[2], s.box[1], s.box[3], s.nodes, " / ".join(scan.explain(s.pos))])
			if not res.no_floor.is_empty():
				h.expect(false, "%s：足元に床が無い目印・中継地点がある（%s）" % [key, res.no_floor])
			for s in res.hard:
				h.expect(false, "%s：限界の跳びでしか戻れない所がある（高さ %.2f〜%.2f、x %.1f〜%.1f、z %.1f〜%.1f）" % [key, s.y0, s.y1,
					s.box[0], s.box[2], s.box[1], s.box[3]])
			var seen := {}
			for hg in res.hangs:
				# 0.1 m ごとに 1 つ（近くても止まる所と落ちる所がある：r02 の山の角と柱の角）
				var k := Vector3i(roundi(hg.pos.x * 10), roundi(hg.pos.y * 10), roundi(hg.pos.z * 10))
				if seen.has(k):
					continue
				seen[k] = true
				hang_checked += 1
				var r: Dictionary = await _settles(g, hg.pos)
				h.expect(r.ok, "%s：(%.2f, %.2f, %.2f) で体が縁に引っかかって宙に止まる（(%.2f, %.2f, %.2f) から下りた所。止まった所 (%.2f, %.2f, %.2f)）" % [key,
					hg.pos.x, hg.pos.y, hg.pos.z, hg.from.x, hg.from.y, hg.from.z, r.pos.x, r.pos.y, r.pos.z])
			h.free_game(g)
			await h.tree.physics_frame
	h.expect(rooms >= 40, "第 1 章の部屋を段階ごとに調べた（%d）" % rooms)
	print("    部屋と段階 %d、宙づりの候補を実際に確かめた %d" % [rooms, hang_checked])


## 形の調べが、分かりきった詰み（深さ 3 m の穴）と宙づり（壁と箱の間の 0.5 m のすき間）を見つける。
## 浅い穴（1.5 m）・広いすき間（1 m）は見つけない
func test_reach_scan_finds_known_traps() -> void:
	var cases := [
		# [穴の深さ, すき間, 詰みがある, 宙づりがある]
		[3.0, 1.0, true, false],
		[1.5, 1.0, false, false],
		[1.5, 0.5, false, true],
	]
	for c in cases:
		var depth: float = c[0]
		var gap: float = c[1]
		var room := {"name": "t", "playerStart": "start", "markers": {"start": {"pos": [0, 0, -8]}},
			"geometry": [
				# 床 20 × 20 の真ん中に 4 × 4 の穴
				{"t": "box", "pos": [0, -depth, -6], "size": [20, depth, 8]},
				{"t": "box", "pos": [0, -depth, 6], "size": [20, depth, 8]},
				{"t": "box", "pos": [-6, -depth, 0], "size": [8, depth, 4]},
				{"t": "box", "pos": [6, -depth, 0], "size": [8, depth, 4]},
				{"t": "box", "pos": [0, -depth - 1, 0], "size": [20, 1, 20]},
				# 東の壁と、壁から gap 離した高さ 1 m の箱
				{"t": "box", "pos": [10.5, 0, 0], "size": [1, 4, 20]},
				{"t": "box", "pos": [10 - gap - 1, 0, 6], "size": [2, 1, 2]},
			],
			"props": [{"type": "exit", "id": "x", "to": "a", "pos": [0, 0, -9], "size": [4, 3, 1]}]}
		var g := GameSim.new()
		var vp := SubViewport.new()
		vp.own_world_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		vp.size = Vector2i(2, 2)
		h.tree.root.add_child(vp)
		vp.add_child(g)
		g.setup({"world": World.from_dict({"areas": [{"id": "t", "rooms": {"a": room}}]}), "tuning": TestHelpers.default_tuning(), "seed": 1})
		await h.settle()
		var res := ReachScan.new(g).run()
		h.expect(res.stuck.is_empty() != c[2], "深さ %.1f m の穴：詰み %s（%d）" % [depth, "あり" if c[2] else "なし", res.stuck.size()])
		var hang := false
		for hg in res.hangs:
			if hg.pos.x > 8.0 and hg.pos.z > 4.5 and hg.pos.z < 7.5:
				hang = true
		h.expect(hang == c[3], "壁と箱の間 %.1f m：宙づりの候補 %s" % [gap, "あり" if c[3] else "なし"])
		h.free_game(g)
		await h.tree.physics_frame


## 実際に歩く：start（台の上）から dir の向きへゆっくり歩き、足が離れたら倒すのをやめる。止まったら接地していて、
## そこから back の所へ歩いて（跳んで）戻れる（back が null なら戻らない：縦坑の下りなど）
## jumps：戻るときに跳ぶボタンも押す（住人・端末のそばでは跳ぶボタンが「話す・調べる」になるので、そこでは押さない）
func _walk_off(g: GameSim, start: Vector3, dir: Vector2, back, what: String, jumps := true) -> void:
	var d := dir.normalized()
	var yaw := atan2(d.x, d.y)
	g.player.teleport(start, yaw)
	g.cam.yaw = yaw
	await h.run(g, 4, {})
	h.expect(g.player.grounded, "%s：台の上に立てる（%.2f, %.2f, %.2f）" % [what, g.player.pos.x, g.player.pos.y, g.player.pos.z])
	var left := false
	for i in TestHelpers.seconds(1.5):
		g.cam.yaw = yaw
		await h.run(g, 1, {"move_y": 0.0 if left else 0.25})
		if not g.player.grounded:
			left = true
	await h.run(g, TestHelpers.seconds(0.6), {})
	var p: Vector3 = g.player.pos
	h.expect(g.player.grounded, "%s：下りたところで接地している（宙に止まらない。%.2f, %.2f, %.2f）" % [what, p.x, p.y, p.z])
	if back == null:
		return
	var ok := await h.run_until(g, TestHelpers.seconds(4), func(i):
		var q: Vector3 = g.player.pos
		g.cam.yaw = atan2(back.x - q.x, back.z - q.z)
		return {"move_y": 1.0, "jump": jumps and i % 30 < 8}
	, func(): return g.player.grounded and Vector2(g.player.pos.x - back.x, g.player.pos.z - back.z).length() < 1.0)
	h.expect(ok, "%s：そこから部屋の中へ戻れる（%.2f, %.2f, %.2f）" % [what, g.player.pos.x, g.player.pos.y, g.player.pos.z])


## 体より狭いすき間（家具と壁・柱の間）へ落ちてはさまった体は、縁の角と壁に支えられて立っている（接地し、跳べて、歩いて出られる）。
## 前は接地しないまま宙に浮き続け、落ちる動作のまま跳べず、落ちる速さだけが増えた（Phys.wedged、2026-12-28）
func test_wedged_in_gap_stands() -> void:
	# [部屋, 台の上の始めの位置, 歩く向き, 説明]：台の上から歩いて（ふつうの操作だけで）すき間へ下りる
	var g := _game("ch1.guild", ["ch1.chores_started"])
	await h.settle()
	for x in [-9.2, -7.6, -4.9]:
		await _walk_off(g, Vector3(x, 1.12, 7.0), Vector2(0, 1), Vector3(x, 0, 4.0), "リタの受付台の上から後ろの壁の方へ（x %.1f）" % x)
		await _wedge_jump(g, Vector3(x, 1.10, 7.65), "受付台と後ろの壁の間（x %.1f）" % x)
	h.free_game(g)
	g = _game("ch1.r05", ["ch1.got_spark"])
	await h.settle()
	for x in [-2.7, -2.3]:
		await _walk_off(g, Vector3(x, 0.30, 9.8), Vector2(0, 1), Vector3(-2.4, 0, 7.0), "r05 の低い箱の上から厚い壁の方へ（x %.1f）" % x)
		await _wedge_jump(g, Vector3(x, 0.17, 10.55), "r05 の低い箱と厚い壁の間（x %.1f）" % x)
		# 速く落ちてすき間に 1.5 cm 食い込んだ体（二度目の確かめの細い体の分）も同じ
		await _wedge_jump(g, Vector3(x, 0.09, 10.562), "r05 の低い箱と厚い壁の間に食い込んだ所（x %.1f）" % x)
	h.free_game(g)
	g = _game("ch1.mid", ["ch1.chores_started"])
	await h.settle()
	for p in [Vector3(-10.65, 0.70, 10.17), Vector3(7.35, 0.70, 10.17), Vector3(44.67, 0.70, 7.25)]:
		await _wedge_jump(g, p, "町の中段の鉢・箱と細い柱の間 %s" % str(p))
	h.free_game(g)


## 位置 p のすき間へ、入力なしで少し上から落とす：20 刻みのうちに立ち、跳べる
func _wedge_jump(g: GameSim, p: Vector3, what: String) -> void:
	g.player.teleport(p + Vector3(0, 0.05, 0), 0.0)
	g.player.grounded = false
	var air := [0]
	await h.run(g, 40, func(_i):
		if not g.player.grounded:
			air[0] += 1
		return {})
	h.expect(g.player.grounded and air[0] <= 20, "%s：立っている（接地 %s、宙にいた %d 刻み、%s）" % [what, g.player.grounded, air[0], str(g.player.pos)])
	var y0: float = g.player.pos.y
	var top := [y0]
	await h.run(g, 30, func(i):
		top[0] = maxf(top[0], g.player.pos.y)
		return {"jump": i < 15})
	h.expect(top[0] - y0 > 0.5, "%s：跳べる（上がった高さ %.2f m）" % [what, top[0] - y0])
	await h.run(g, 60, {})


## 家具と壁のすき間がどの広さでも、入力なし・壁へ押す・箱へ押すのどれでも、落ちた体は宙に止まらない（立つか、床まで落ちる）。
## 支えの無い所（2 つの壁の間の宙）では立たない
func test_wedge_gap_widths() -> void:
	var g := _game("ch1.training", [])
	await h.settle()
	var st: Vector3 = g.player.pos + Vector3(0, 0, 4.0)
	g.phys.add_box(st + Vector3(0, 0.5, 0), Vector3(1.0, 0.5, 1.0))
	var worst := [0, ""]
	for gap in [0.36, 0.40, 0.45, 0.50, 0.55, 0.60, 0.65, 0.69, 0.75]:
		var wall := g.phys.add_box(st + Vector3(0, 1.5, -1.0 - gap - 0.5), Vector3(3.0, 1.5, 0.5))
		await h.settle()
		for mode in ["none", "wall", "box"]:
			g.player.teleport(st + Vector3(0.1, 1.3, -1.0 - gap + 0.352), 0.0)
			g.player.grounded = false
			g.cam.yaw = PI if mode == "wall" else 0.0
			var hang := [0, 0, g.player.pos.y]
			await h.run(g, 60, func(_i):
				var y: float = g.player.pos.y
				hang[0] = hang[0] + 1 if not g.player.grounded and _i > 0 and absf(y - hang[2]) < 0.002 else 0
				hang[1] = maxi(hang[1], hang[0])
				hang[2] = y
				return {} if mode == "none" else {"move_y": 1.0})
			if hang[1] > worst[0]:
				worst = [hang[1], "すき間 %.2f m・%s" % [gap, mode]]
			h.expect(g.player.grounded, "すき間 %.2f m（%s）：止まったとき接地している（%s）" % [gap, mode, str(g.player.pos - st)])
		g.phys.remove(wall)
	h.expect(worst[0] <= 5, "すき間へ落ちて宙に止まらない（いちばん長い %d 刻み：%s）" % worst)
	h.free_game(g)


## 箱の角と壁に同時に当たる所（横へは抜けられる）へ落ちても、面から面へ向きを変えるだけで止まらず、交わる線に沿って抜けるか立つ
## （隠し部屋 r14 の宝箱と北の柱の間、町の下段の収納箱と建物の角の間。前は最大 41 刻み・69 刻み宙に止まった）
func test_corner_slide_does_not_hang() -> void:
	var worst := [0, ""]
	for c in [["ch1.r14", ["ch1.drill_developed"], Vector3(-3.9, 0.76, -4.29), Vector3(0.1, 0, 0), 9],
			["ch1.lower", ["ch1.chores_started"], Vector3(47.70, 1.15, 7.35), Vector3(0.01, 0, 0), 9]]:
		var g := _game(c[0], c[1])
		await h.settle()
		for k in int(c[4]):
			for deg in [-1, 0, 90, 180, 270]:
				var at: Vector3 = c[2] + c[3] * k
				g.player.teleport(at, 0.0)
				g.player.grounded = false
				g.cam.yaw = maxf(deg, 0.0) * U.DEG
				# [続けて止まっている刻み, 前の刻みの高さ, いちばん長い]
				var hang := [0, g.player.pos.y, 0]
				await h.run(g, 45, func(i):
					var y: float = g.player.pos.y
					if i > 1 and not g.player.grounded and absf(y - hang[1]) < 0.002:
						hang[0] += 1
						hang[2] = maxi(hang[2], hang[0])
					else:
						hang[0] = 0
					hang[1] = y
					return {} if deg < 0 else {"move_y": 1.0})
				if hang[2] > worst[0]:
					worst = [hang[2], "%s %s、入力 %s" % [c[0], str(at), "なし" if deg < 0 else "%d 度" % deg]]
		h.free_game(g)
	h.expect(worst[0] <= 12, "箱の角と壁の間で宙に止まらない（いちばん長い %d 刻み：%s）" % worst)


## 落ちながら箱の縁の角へ押し込み続けても、縁に張りついて宙に止まらない（箱の縁に体の底が 0.05〜0.34 m 掛かった所から）
func test_press_into_edge_falls() -> void:
	var g := _game("ch1.training", [])
	await h.settle()
	var st: Vector3 = g.player.pos + Vector3(0, 0, 4.0)
	g.phys.add_box(st + Vector3(0, 0.5, 0), Vector3(1.0, 0.5, 1.0))
	await h.settle()
	var worst := [0, ""]
	# 縁の角の途中（上の面より 5 cm 以上低く、床より高い）で立っていることになった刻み。ここで立つと、届かない高さの箱へ縁から跳び直せる
	var stood := [0, ""]
	for d in [0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.34]:
		for c in [[0.0, 7.0], [45.0, 7.0], [0.0, 0.0], [45.0, 0.0]]:
			var deg: float = c[0]
			var at := "縁から %.2f m・%d 度・初めの速さ %d" % [d, int(deg), int(c[1])]
			var r2 := Player.RADIUS * Player.RADIUS
			g.player.teleport(st + Vector3(0, 1.0 - Player.RADIUS + sqrt(r2 - d * d) + 0.004, -1.0 - d), 0.0)
			g.player.grounded = false
			g.cam.yaw = deg * U.DEG
			g.player.vel = U.yaw_to_dir(g.cam.yaw) * float(c[1])
			var hang := [0, g.player.pos.y]
			await h.run(g, 60, func(_i):
				var y: float = g.player.pos.y
				if _i > 0 and not g.player.grounded and absf(y - hang[1]) < 0.002:
					hang[0] += 1
				hang[1] = y
				if g.player.grounded and y - st.y > 0.4 and y - st.y < 0.95:
					stood[0] += 1
					stood[1] = at
				return {"move_y": 1.0})
			if hang[0] > worst[0]:
				worst = [hang[0], at]
	h.expect(worst[0] <= 10, "縁へ押し込みながら落ちても宙に止まらない（いちばん長い %d 刻み：%s）" % worst)
	h.expect(stood[0] == 0, "壁の無い縁の角の途中では、押し込んでも立ったことにならない（%d 刻み：%s）" % stood)
	h.free_game(g)


## 跳んで乗れる高さ（走って 1.8〜2.1 m、ダッシュして 1.8〜2.0 m）の箱へ、近くから跳ぶと、縁で止まらずに乗る。
## 前は（2026-12-28 の途中まで）、上がりながら体の丸い底がまっすぐな縁に続けて当たると、上がる分が消えて縁で落ちた
func test_jump_onto_high_ledges() -> void:
	var g := h.make_game()
	await h.settle()
	var missed := 0
	var tries := 0
	var first := ""
	for top in [1.8, 1.9, 2.0, 2.1]:
		var bx := g.phys.add_box(Vector3(0, top * 0.5, 5.0), Vector3(8.0, top * 0.5, 4.0))
		await h.settle()
		for deg in [0.0, 30.0]:
			for dash in [false, true]:
				# ダッシュして 2.05 m 以上の箱へ跳ぶと、頂点の手前で縁に当たって落ちることがある（前から同じ）ので、確かめない
				if dash and top > 2.05:
					continue
				for d in [0.36, 0.6, 1.0, 1.4, 2.0]:
					g.player.teleport(Vector3(-0.5, 0.01, 1.0 - d), 0.0)
					g.cam.yaw = deg * U.DEG
					await h.run(g, 3, {})
					# ダッシュのときは、ダッシュを始めて 4 刻み目に跳ぶ
					var from := 4 if dash else 0
					var ok := await h.run_until(g, 60, func(i):
						return {"move_y": 1.0, "dash": dash and i < 2, "jump": i >= from and i < from + 30}
					, func(): return g.player.grounded and g.player.pos.y > top - 0.05)
					tries += 1
					if not ok:
						missed += 1
						if first == "":
							first = "高さ %.1f m・%d 度・%s・箱から %.2f m：%s" % [top, int(deg), "ダッシュして" if dash else "走って", d, str(g.player.pos)]
					# ダッシュの間を空ける
					g.player.teleport(Vector3(0, 0.01, -3.0), 0.0)
					await h.run(g, 30, {})
		g.phys.remove(bx)
	h.expect(missed == 0, "跳んで乗れる高さの箱に、近くから跳んで乗れる（%d 回のうち %d 回乗れない。初めの 1 回：%s）" % [tries, missed, first])
	h.free_game(g)


## 体より少し狭いすき間（低い箱 2 つの角の間）へ歩いて押し込み続けても、床に立ったまま（接地が切れたり戻ったりして着地の音を繰り返さない）。
## 前は r06 の低い箱 2 つの間で、1 秒に約 20 回着地の音が出て、走る動作と落ちる動作が入れ替わり続けた
func test_push_into_narrow_gap_stays_grounded() -> void:
	var g := _game("ch1.r06", ["ch1.fell_to_b2"])
	await h.settle()
	for deg in [45.0, 55.0, 60.0, 65.0]:
		for stick in [0.4, 0.7, 1.0]:
			var dir := Vector3(1, 0, 0).rotated(Vector3.UP, deg * U.DEG)
			g.player.teleport(Vector3(-7.2, 0.01, -4.0), 0.0)
			g.cam.yaw = atan2(dir.x, dir.z)
			await h.run(g, 3, {})
			g.drain_events()
			var n := [0, 0]
			await h.run(g, 150, func(_i):
				for ev in g.drain_events():
					if ev.type == "sfx" and ev.id == "land":
						n[0] += 1
				if not g.player.grounded:
					n[1] += 1
				return {"move_y": stick})
			var what := "%d 度・倒す量 %.1f（止まった所 %s）" % [int(deg), stick, str(g.player.pos)]
			h.expect(n[0] <= 2 and n[1] <= 10, "箱の角の間へ押し込んでも立ったまま：%s、着地の音 %d 回、宙にいた %d 刻み" % [what, n[0], n[1]])
			# そこから跳べる
			var y0: float = g.player.pos.y
			await h.run(g, 14, {"jump": true})
			h.expect(g.player.pos.y > y0 + 1.0, "そこから跳べる：%s、上がった高さ %.2f m" % [what, g.player.pos.y - y0])
			await h.run(g, 50, {})
	h.free_game(g)


## ハルの家：ベッドから西の壁・北の壁の方へ下りても、ベッドと壁の間に引っかからない（前は 0.6 m・0.5 m のすき間で宙づりのまま出られなかった）
func test_home_bed_no_hang() -> void:
	var g := _game("ch1.home", ["ch1.chores_started"])
	await h.settle()
	var mid := Vector3(0, 0, 0)
	await _walk_off(g, Vector3(-5.0, 0.62, 2.0), Vector2(-1, 0), mid, "ベッドから西の壁の方へ")
	await _walk_off(g, Vector3(-5.0, 0.62, 4.6), Vector2(-1, 0), mid, "ベッドの奥から西の壁の方へ")
	await _walk_off(g, Vector3(-5.5, 0.62, 5.0), Vector2(-1, 1), mid, "ベッドから北西の角の方へ")
	await _walk_off(g, Vector3(-4.6, 0.62, 5.0), Vector2(0, 1), mid, "ベッドから北の壁の方へ")
	h.free_game(g)


## 回収屋ギルド：バートンの頭から受付台の方へ、掲示板の端末から板の方へ、2 つの受付台の間へ下りても引っかからない
func test_guild_counters_no_hang() -> void:
	var g := _game("ch1.guild", ["ch1.chores_started"])
	await h.settle()
	var mid := Vector3(0, 0, -2)
	# バートンのそばでは跳ぶボタンが「話す」になる。受付台の上を歩いて端から下りる
	var past_counter := Vector3(4.0, 0, 6.5)
	await _walk_off(g, Vector3(0.0, 1.62, 5.0), Vector2(0, 1), past_counter, "バートンの頭から受付台の方へ", false)
	await _walk_off(g, Vector3(0.2, 1.62, 5.0), Vector2(0, 1), past_counter, "バートンの頭から受付台の方へ（右寄り）", false)
	await _walk_off(g, Vector3(7.0, 1.22, 6.5), Vector2(0, 1), mid, "掲示板の端末から板の方へ", false)
	await _walk_off(g, Vector3(-3.7, 1.12, 6.8), Vector2(1, 0), mid, "リタの受付台から隣の台の方へ", false)
	h.free_game(g)


## 縦坑（r11）：上の足場から壁ぎわの角の方へ、下から 2 つ目の足場から南の壁の方へ歩いても、壁と足場の間に引っかからない
## （前は上の足場の壁ぎわに 0.5 m 四方のすき間が 2 つ、下から 2 つ目の足場と南の壁の間に 0.5 m のすき間があった）
func test_r11_top_landing_no_hang() -> void:
	var g := _game("ch1.r11", ["ch1.frame_fitted", "ch1.blade_online"])
	await h.settle()
	# 足場の端から縦坑へ落ちるのは下りの道（下の足場か床に立つ）
	await _walk_off(g, Vector3(-5.6, 21.02, -3.3), Vector2(0, 1), null, "上の足場の西の壁ぎわを北へ")
	await _walk_off(g, Vector3(-3.3, 21.02, -5.6), Vector2(1, 0), null, "上の足場の南の壁ぎわを東へ")
	# 下から 2 つ目の足場（上面 4.2 m）から南の壁の方へ（前は壁との間が 0.5 m 空いていた）
	await _walk_off(g, Vector3(0.5, 4.22, -4.5), Vector2(0, -1), null, "下から 2 つ目の足場から南の壁の方へ")
	await _walk_off(g, Vector3(-0.6, 4.22, -5.0), Vector2(-0.3, -1), null, "下から 2 つ目の足場から南西の角の方へ")
	h.free_game(g)


## 伝導路（r15）：宝箱の上から東の壁の方へ下りても、宝箱と壁の間に引っかからない（前は 0.6 m のすき間で宙づりのまま出られなかった）
func test_r15_chest_no_hang() -> void:
	var g := _game("ch1.r15", ["ch1.drive_powered"])
	await h.settle()
	var mid := Vector3(5, 0, 8)
	await _walk_off(g, Vector3(9.0, 0.82, 9.6), Vector2(1, 0), mid, "宝箱から東の壁の方へ")
	await _walk_off(g, Vector3(9.0, 0.82, 10.4), Vector2(1, 0.3), mid, "宝箱から北東の方へ")
	h.free_game(g)


## 歯車の間（r13）：低いリフト lift1（底 0.1〜3.6 m）の下に立っていても、下りてくるリフトはハルの頭の上で止まり、どくとまた下りる
## （前はリフトがハルの体を床の中へ押し込み、床の板に挟まって動けなくなった。GameSim._mover_overlaps_player）
func test_r13_lift_does_not_crush() -> void:
	var g := _game("ch1.r13", ["ch1.drive_powered", "ch1.r13.cleared"])
	await h.settle()
	var mv: Props.Mover = g.movers.filter(func(m): return m.id == "ch1.r13.lift1")[0]
	await h.run_until(g, TestHelpers.seconds(20), {}, func(): return mv.t > 0.95)
	for spot in [Vector3(-5.5, 0, 5.0), Vector3(-6.9, 0, 6.4)]:
		g.player.teleport(spot, PI)
		g.cam.yaw = PI
		await h.run(g, TestHelpers.seconds(6), {})
		var p: Vector3 = g.player.pos
		h.expect(p.y > -0.05 and g.player.grounded, "リフトの下に立っていても、床の上に立ったまま（%.2f, %.2f, %.2f）" % [p.x, p.y, p.z])
		h.expect(mv.pos.y >= p.y + Player.HEIGHT, "リフトはハルの頭の上で止まる（リフトの底 %.2f）" % mv.pos.y)
		# 南へどく
		var out := await h.run_until(g, TestHelpers.seconds(3), func(_i):
			g.cam.yaw = PI
			return {"move_y": 1.0}
		, func(): return g.player.pos.z < 2.5)
		h.expect(out and g.player.grounded, "リフトの下から歩いて出られる（%.2f, %.2f, %.2f）" % [g.player.pos.x, g.player.pos.y, g.player.pos.z])
		var down := await h.run_until(g, TestHelpers.seconds(10), {}, func(): return mv.t < 0.02)
		h.expect(down, "どいたら、リフトは下まで下りる（t %.2f）" % mv.t)
		await h.run_until(g, TestHelpers.seconds(20), {}, func(): return mv.t > 0.95)
	h.free_game(g)



## ヤーナの工房：作業台の端末の上から作業台の方へ下りても、端末と作業台の間（前は 0.4 m）に引っかからない
func test_workshop_bench_no_hang() -> void:
	var g := _game("ch1.workshop", ["ch1.chores_started"])
	await h.settle()
	# ヤーナ・端末のそばでは跳ぶボタンが「話す・調べる」になるので、戻るときは跳ばない
	await _walk_off(g, Vector3(-5.25, 1.22, 4.5), Vector2(0, 1), Vector3(-5.0, 0, 0), "作業台の端末から作業台の方へ", false)
	await _walk_off(g, Vector3(-4.75, 1.22, 4.5), Vector2(0, 1), Vector3(-5.0, 0, 0), "作業台の端末から作業台の方へ（右寄り）", false)
	h.free_game(g)


## ジャンク溜まり（r02）：折れた柱の上から南西（がらくたの山の角）へ下りても、山の角と柱の間に引っかからない
func test_r02_pile_corner_no_hang() -> void:
	var g := _game("ch1.r02", ["ch1.got_spark"])
	await h.settle()
	await _walk_off(g, Vector3(-5.5, 3.22, -1.5), Vector2(-1, -1), Vector3(-2.0, 0, -4.0), "折れた柱の上から南西へ")
	await _walk_off(g, Vector3(-5.3, 3.22, -1.3), Vector2(-1, -1), Vector3(-2.0, 0, -4.0), "折れた柱の上から南西へ（奥から）")
	h.free_game(g)


## 隠し部屋 r14（ライフコア）は、近道のレバー（r17）をいつ引いても、引かなくても取り逃さない（N14、2026-11-05）。
## 崩落（r05）は一度きりの一方通行なので、ドリルを手にして町から遺構へ戻るとき、駆動層へ下りる道は近道のエレベーター（r02 ↔ r17）だけ。
## 前はレバーを引かずにボスまで進むと、エレベーターが開かないまま章が終わり、r14 へ行けなくなった。
## 今はオルドの再始動（ch1.ordo_restarted）で遺構に動力が戻り、エレベーターが開く。
## レバーは、それより前に外殻層・町へ戻る道を開ける褒美のまま（再始動の前は、引かないと開かない）。
## 部屋のつながりは出口（lock・when・unless）だけでたどり（台本で移る崩落はたどらない）、通る部屋の中
## （r02 の入口からエレベーター、r17 の中、r12 のエレベーターからひびの壁、r14 の入口からライフコア）は、形の調べ（ReachScan）で見る
func test_r14_reachable_in_every_order() -> void:
	var g := _game("ch1.mid", [], true)
	await h.settle()
	var main: Array = GameSim.CH1_ORDER.filter(func(f): return f != "ch1.shortcut_open")
	var drill := main.find("ch1.drill_developed")
	var restart := main.find("ch1.ordo_restarted")
	var spark := main.find("ch1.got_spark")
	# レバーを引く時：駆動回廊 r12（r17 の隣）に着いてから章の終わりまでのどこか。-1 は引かない
	var lever_at: Array = [-1]
	for i in range(main.find("ch1.first_beacon"), main.size()):
		lever_at.append(i)
	var cases := 0
	for at in lever_at:
		for s in main.size():
			g.story.flags.clear()
			for k in s + 1:
				g.set_flag(main[k])
			# 禁足扉（町の下段の扉）：ヤーナが父の銃を渡すときに開ける（夜の禁足扉。ニコを追う間に開いた扉は、救ったあと閉じる）
			if s >= spark:
				g.set_flag("ch1.gate_open")
			if at >= 0 and at <= s:
				g.set_flag("ch1.shortcut_open")
			g.drain_events()
			var lever := g.flag("ch1.shortcut_open")
			var what := "レバー：%s・%s まで" % ["引かない" if at < 0 else "%s の後に引く" % main[at], main[s]]
			var open := _exit_usable(g, "ch1.r02", "ch1.r02.to_r17") and _exit_usable(g, "ch1.r17", "ch1.r17.to_r02")
			if s >= restart:
				h.expect(open, "%s：オルドの再始動の後は、近道のエレベーターが両側から動く" % what)
			elif s >= spark:
				h.expect(open == lever, "%s：再始動の前は、レバーを引いたときだけ近道が開く（開いている %s）" % [what, open])
			if s >= drill:
				var seen: Dictionary = await _rooms_by_exits(g, "ch1.mid")
				h.expect(seen.has("ch1.r14"), "%s：町から隠し部屋 r14 へ行ける（行ける部屋 %d）" % [what, seen.size()])
			if s >= restart:
				# 帰り道：再始動の後に町から行けるどの部屋からも、出口をたどって町へ戻れる。
				# 前は縦坑 r16 のリフトで B4（r18〜r20）へ下りると上へ戻る出口が無く、出られなかった。
				# 再始動までに必ず通った B2 の部屋の中の進み（封印・訓練・制圧・弁）も済んだことにする
				for f in ["switch.ch1.r04.v1", "switch.ch1.r04.v2", "ch1.r07.seal_open", "ch1.r08.trained", "ch1.r09.cleared", "switch.ch1.r10.valve", "cleared.r10_w1"]:
					g.set_flag(f)
				# 章の終わりまでレバーを引かないときは、どの部屋も入った目印から形の調べで行ける出口だけをたどる（every）。
				# 前は扉の無い部屋の中を見なかったので、穴の上の目印（r12 の from_r13）で帰り道が切れていても通った
				var every: bool = at < 0 and s == main.size() - 1
				if every:
					_reach_cache.clear()
				var stuck: Array = []
				var states: Dictionary = await _exit_states(g, "ch1.mid", "start", every)
				for k in states:
					var back: Dictionary = await _rooms_by_exits(g, states[k][0], states[k][1], every)
					if not back.has("ch1.mid"):
						stuck.append(k)
				h.expect(stuck.is_empty(), "%s：町から行けるどの部屋からも町へ戻れる（戻れない所 %s）" % [what, stuck])
				var far := states.values().map(func(v): return v[0])
				h.expect(far.has("ch1.r05") and far.has("ch1.r20") and (s < drill or far.has("ch1.r14")), "%s：帰り道の調べに r05・r20（ドリルの後は r14 も）が入っている（%d 所）" % [what, states.size()])
				if every:
					_reach_cache.clear()
			cases += 1
	h.free_game(g)
	h.expect(cases > 100, "順番の組み合わせを調べた（%d）" % cases)
	# 部屋の中：レバーを引かないまま、ドリルを手にした後（章の終わりまで）。ひびの壁は壊した後
	var late: Array = main.slice(0, drill + 1)
	var path := [["ch1.r01", "ch1.r02", "ch1.r17"], ["ch1.r02", "ch1.r17", "ch1.r12"], ["ch1.r17", "ch1.r12", "ch1.r14"]]
	for p in path:
		var fl: Array = late + (["broken.ch1.r12.crack"] if p[1] == "ch1.r12" else [])
		h.expect(await _walks_through(fl, p[0], p[1], p[2]), "%s に %s から入って、%s への出口へ歩いて行ける" % [p[1], p[0], p[2]])
	h.expect(await _walks_through(late, "ch1.r17", "ch1.r12", "", Vector3(-8.5, 0, -14)), "r12 のひびの壁（壊す前）の前まで行ける")
	h.expect(await _walks_through(late, "ch1.r12", "ch1.r14", "", Vector3(0, 0.8, 0)), "r14 の入口からライフコアの所へ行ける")


## 部屋のつながりの調べ（_rooms_by_exits）は、閉じた扉もゲームと同じ決まりで見る：禁足扉（町の下段の扉。鍵 ch1.gate_open）が閉じている間は
## 町から遺構 r01 へ行けず、開くと行ける。換気室 r04 の扉（弁 2 つで開く）が閉じている間は、r04 の奥の崩落床の部屋 r05 へ行けない。
## 前は出口だけを見て扉を見なかったので、扉がふさぐ道も「行ける」と数えた（門が閉じていても r01 へ行けるとみなした）
func test_exit_graph_honours_doors() -> void:
	var main: Array = GameSim.CH1_ORDER.filter(func(f): return f != "ch1.shortcut_open")
	var g := _game("ch1.mid", main.slice(0, main.find("ch1.scolded") + 1), true)
	await h.settle()
	var seen: Dictionary = await _rooms_by_exits(g, "ch1.mid")
	h.expect(seen.has("ch1.lower") and not seen.has("ch1.r01"), "禁足扉が閉じている間、町から遺構 r01 へは行けない（%s）" % [seen.keys()])
	# 夜、ヤーナが父の銃を渡して禁足扉を開ける
	g.set_flag("ch1.got_spark")
	g.set_flag("ch1.gate_open")
	seen = await _rooms_by_exits(g, "ch1.mid")
	h.expect(seen.has("ch1.r01") and seen.has("ch1.r04"), "禁足扉が開くと遺構へ行ける（%s）" % [seen.keys()])
	h.expect(not seen.has("ch1.r05"), "換気室 r04 の扉が閉じている間は、奥の r05 へ行けない（%s）" % [seen.keys()])
	g.set_flag("switch.ch1.r04.v1")
	g.set_flag("switch.ch1.r04.v2")
	seen = await _rooms_by_exits(g, "ch1.mid")
	h.expect(seen.has("ch1.r05"), "弁を 2 つ撃つと扉が開き、r05 へ行ける（%s）" % [seen.keys()])
	# 出口に鍵が無くても、扉だけで道がふさがる（第 1 章でこの形は禁足扉だけなので、近道の部屋 r17 を仕切る扉・町の下段への階段をふさぐ扉を足して見る）。
	# 鍵の開かない自動・調べる扉と、鍵が無くても自分では開かない扉（opens がほかの値）は閉じている。鍵の無い扉は開く
	g.set_flag("ch1.ordo_restarted")
	var r17: Array = _world.room("ch1.r17").props
	var mid: Array = _world.room("ch1.mid").props
	var wall := {"type": "door", "id": "test.door", "pos": [1.0, 0, 0], "yaw": 90, "size": [14, 8, 0.6]}
	var down: Dictionary = mid.filter(func(p): return p.type == "exit" and p.id == "ch1.mid.to_lower")[0]
	var over := {"type": "door", "id": "test.door", "pos": down.pos, "yaw": 0, "size": [float(down.size[0]) + 3.0, 8, float(down.size[2]) + 3.0]}
	for c in [[r17, wall, {"opens": "auto", "lock": "test.never"}, "ch1.r12", false], [r17, wall, {"lock": "test.never"}, "ch1.r12", false],
			[r17, wall, {"opens": "event"}, "ch1.r12", false], [r17, wall, {}, "ch1.r12", true], [r17, wall, {"opens": "auto"}, "ch1.r12", true],
			[mid, over, {"opens": "auto", "lock": "test.never"}, "ch1.lower", false]]:
		var door: Dictionary = c[1].duplicate()
		door.merge(c[2])
		c[0].append(door)
		seen = await _rooms_by_exits(g, "ch1.mid")
		h.expect(seen.has(c[3]) == c[4], "足した扉 %s：%s へ%s（%s）" % [c[2], c[3], "行ける" if c[4] else "行けない", seen.keys()])
		c[0].erase(door)
	_reach_cache.clear()
	h.free_game(g)


## 第 1 章の部屋と町の、どの目印・中継地点にも、足元に動かない床がある（そこに着いたハルが落ちない）。
## 前は駆動回廊 r12 の from_r13 が奥の足場とピストンの間の穴の上（z=14.5）にあり、歯車の間 r13 から戻ると落ち、
## そこが「直前の足場」になるので落ち続けてやられた（再始動の後、B3 の奥・B4 からの帰り道はここだけ）
func test_markers_have_floor() -> void:
	var main: Array = GameSim.CH1_ORDER.filter(func(f): return f != "ch1.shortcut_open")
	var bad: Array = []
	var n := 0
	for rid in ReachScan.CH1_STATES:
		for last in ["ch1.drive_powered", "ch1.drill_developed"]:
			var g := _game(rid, main.slice(0, main.find(last) + 1), true)
			await h.settle()
			var ex: Array[RID] = []
			for m in g.movers:
				ex.append(m.body.get_rid())
			var pts := {}
			for k in g.geometry.markers:
				pts[k] = g.geometry.markers[k].pos
			for c in g.checkpoints:
				pts[c.id] = c.pos
			for k in pts:
				n += 1
				if g.phys.raycast(pts[k] + Vector3(0, 0.3, 0), Vector3.DOWN, 0.9, Phys.TERRAIN | Phys.BREAKABLE | Phys.PROP, ex).is_empty():
					bad.append("%s %s %s" % [rid, k, pts[k]])
			h.free_game(g)
			await h.tree.physics_frame
	h.expect(n > 150 and bad.is_empty(), "目印・中継地点 %d 個の足元に床がある（無い %s）" % [n, bad])


## 実際のゲームで、近道のエレベーター（r02 の東の扉）へ歩いて入る：レバーを引かないまま、オルドの再始動の前（ボスを倒した所まで）は
## 乗れずに「閉まっている」と出て、再始動の後（ドリルを手にした後）は乗って r17 へ下りられる。下りた先の r17 のレバーは「もう開いている」と出る（N14）
func test_shortcut_opens_after_restart() -> void:
	var main: Array = GameSim.CH1_ORDER.filter(func(f): return f != "ch1.shortcut_open")
	for late in [false, true]:
		var flags: Array = main.slice(0, main.find("ch1.drill_developed" if late else "ch1.boss_defeated") + 1)
		var g := _game("ch1.r02", flags, true)
		await h.settle()
		g.player.teleport(Vector3(8.5, 0, 0), PI / 2)
		g.cam.yaw = PI / 2
		g.drain_events()
		var msgs: Array = []
		await h.run_until(g, TestHelpers.seconds(2.0), {"move_y": 1.0}, func():
			for e in g.drain_events():
				if e.type == "message":
					msgs.append(e.text)
			return g.room_id != "ch1.r02")
		if not late:
			h.expect(g.room_id == "ch1.r02", "再始動の前は、レバーを引かないとエレベーターに乗れない（%s）" % g.room_id)
			h.expect(msgs.any(func(t): return String(t).contains("閉まっている")), "閉まっていると出る（%s）" % [msgs])
			h.free_game(g)
			continue
		h.expect(g.room_id == "ch1.r17", "再始動の後は、レバーを引いていなくてもエレベーターで r17 へ下りられる（%s）" % g.room_id)
		await h.run(g, 10, {})
		# r17 のレバー（端末）の前に立って調べる
		g.player.teleport(Vector3(0, 0, -3.0), PI)
		g.cam.yaw = PI
		g.drain_events()
		await h.run(g, 6, {})
		await h.run(g, 1, {"jump": true})
		msgs = []
		await h.run(g, 30, func(_i):
			for e in g.drain_events():
				if e.type == "message":
					msgs.append(e.text)
			return {})
		h.expect(msgs.has("近道のエレベーターは、もう開いている"), "r17 のレバーは「もう開いている」と出る（%s）" % [msgs])
		h.free_game(g)


## 再始動の後に心臓部前室 r18 へ下りても戻れる：入ってきた扉（南）へ歩くと縦坑 r16 の底に出て、上り下りするリフトで上（町の側）へ上がれる。
## 再始動の前は、その扉はただの壁（出口が無い）。前は再始動の後に B4 へ下りると、上へ戻る出口が無かった
func test_b4_way_back_after_restart() -> void:
	var main: Array = GameSim.CH1_ORDER.filter(func(f): return f != "ch1.shortcut_open")
	for after in [false, true]:
		# 縦坑 r16 の底の待ち伏せ（突撃型）は倒した後とする
		var flags: Array = main.slice(0, main.find("ch1.ordo_restarted" if after else "ch1.boss_defeated") + 1) + ["ch1.r16.cleared"]
		var g := _game("ch1.r18", flags, true)
		await h.settle()
		var at: Vector3 = g.marker("from_r16").pos
		g.player.teleport(at, PI)
		g.cam.yaw = PI
		await h.run_until(g, TestHelpers.seconds(2.0), {"move_y": 1.0}, func(): return g.room_id != "ch1.r18")
		if after:
			h.expect(g.room_id == "ch1.r16" and g.player.pos.y < 0.5, "再始動の後は、r18 の南の扉から縦坑 r16 の底へ出る（%s、y=%.2f）" % [g.room_id, g.player.pos.y])
			# リフトが底に下りてくるのを待って乗り、上まで運ばれる
			var lift: Props.Mover = g.movers.filter(func(m): return m.id == "ch1.r16.lift_powered")[0]
			h.expect(await h.run_until(g, TestHelpers.seconds(12.0), {}, func(): return lift.t >= 1.0), "リフトが底まで下りてくる（t=%.2f）" % lift.t)
			g.player.yaw = PI
			g.cam.yaw = PI
			await h.run_until(g, TestHelpers.seconds(2.0), {"move_y": 1.0}, func(): return lift.carries(g.player.pos) and g.player.pos.z < 1.6)
			var top := await h.run_until(g, TestHelpers.seconds(14.0), {}, func(): return g.player.pos.y > 19.5 and g.player.grounded)
			h.expect(top, "リフトに乗って縦坑の上へ上がれる（y=%.2f）" % g.player.pos.y)
			# 上で歩いて降り、伝導路 r15 への出口まで行ける（落ちない）。前は上の足場とリフトの間に 0.8 m の隙間があり、
			# 歩いて降りると角に載ってから 20 m 下へ落ち、跳ばないと上の足場に乗れなかった
			var low := [100.0]
			var out := await h.run_until(g, TestHelpers.seconds(4.0), {"move_y": 1.0}, func():
				if g.room_id == "ch1.r16":
					low[0] = minf(low[0], g.player.pos.y)
				return g.room_id != "ch1.r16")
			h.expect(out and g.room_id == "ch1.r15" and low[0] > 19.5, "リフトから歩いて降りて r15 へ出る（%s、いちばん低い y=%.2f）" % [g.room_id, low[0]])
		else:
			h.expect(g.room_id == "ch1.r18", "再始動の前は、r18 の南の扉は出口ではない（%s）" % g.room_id)
		h.free_game(g)


## 縦坑 r16 の上で、上の足場とリフトの間を歩いて渡れる（隙間に落ちない）。再始動の前（乗ると下りる ride）は上の足場からリフトへ、
## 再始動の後（上り下りする pingpong。部屋に入った時は上で 3 秒止まっている）はリフトから上の足場へ。ゆっくり倒しても、リフトの中ほど・端からでも。
## 前は上の足場の縁（z=-2.4）とリフトの北の端（z=-1.6）の間が 0.8 m 空いていて、どちら向きでも角に載ってから 20 m 下へ落ちた
func test_r16_lift_top_no_gap() -> void:
	var main: Array = GameSim.CH1_ORDER.filter(func(f): return f != "ch1.shortcut_open")
	for after in [false, true]:
		var flags: Array = main.slice(0, main.find("ch1.ordo_restarted" if after else "ch1.drive_powered") + 1) + ["ch1.r16.cleared"]
		for x in [0.0, -2.0, 2.0]:
			for stick in [1.0, 0.4, 0.25]:
				var g := _game("ch1.r16", flags)
				await h.settle()
				var lift: Props.Mover = g.movers[0]
				var low := [100.0]
				if after:
					g.player.teleport(Vector3(x, 20.05, -1.0), PI)
					g.cam.yaw = PI
					await h.run_until(g, TestHelpers.seconds(4.0), {"move_y": stick}, func():
						low[0] = minf(low[0], g.player.pos.y)
						return g.player.pos.z < -4.0)
					h.expect(g.player.pos.z < -4.0 and low[0] > 19.9, "再始動の後：リフトから上の足場へ歩いて渡れる（x=%.1f・倒し %.2f：z=%.2f、いちばん低い y=%.2f）" % [x, stick, g.player.pos.z, low[0]])
				else:
					g.player.teleport(Vector3(x, 20.05, -3.5), 0.0)
					g.cam.yaw = 0.0
					# 体がすっかりリフトの上に乗ったら手を離す。ハルはリフトと一緒に下り、リフトより先に底へ落ちない
					var fell := [false]
					var north_edge: float = lift.pos.z - lift.size.z * 0.5
					await h.run_until(g, TestHelpers.seconds(4.0), {"move_y": stick}, func():
						fell[0] = fell[0] or g.player.pos.y < lift.pos.y + lift.size.y - 0.5
						return g.player.pos.z > north_edge + Player.RADIUS and g.player.grounded)
					await h.run_until(g, TestHelpers.seconds(8.0), {}, func():
						fell[0] = fell[0] or g.player.pos.y < lift.pos.y + lift.size.y - 0.5
						return lift.t >= 1.0)
					h.expect(lift.t >= 1.0 and not fell[0] and g.player.pos.y < 0.5, "再始動の前：上の足場からリフトへ歩いて乗り、底まで運ばれる（x=%.1f・倒し %.2f：落ちた=%s、t=%.2f、y=%.2f）" % [x, stick, fell[0], lift.t, g.player.pos.y])
				h.free_game(g)


## 縦坑 r16 の上の足場の縁（リフトの 2 cm 手前）に立っても、再始動の前のリフト（乗ると下りる ride）は動かない（乗ってから下りる）。
## 乗っているかの見方（足場の外 0.15 m まで）だけで動かすと、縁に立つと 0.4 m 下りては戻るのを繰り返した
func test_r16_ride_lift_waits_at_ledge_edge() -> void:
	var main: Array = GameSim.CH1_ORDER.filter(func(f): return f != "ch1.shortcut_open")
	var g := _game("ch1.r16", main.slice(0, main.find("ch1.drive_powered") + 1))
	await h.settle()
	var lift: Props.Mover = g.movers[0]
	var edge: float = lift.pos.z - lift.size.z * 0.5
	var moved := [0.0, 0]
	for z in [edge - 0.03, edge - 0.08, edge - 0.14]:
		g.player.teleport(Vector3(0.5, 20.02, z), 0.0)
		await h.run(g, 60, func(_i):
			moved[0] = maxf(moved[0], lift.t)
			for e in g.drain_events():
				if e.type == "sfx" and e.id == "lift":
					moved[1] += 1
			return {})
	h.expect(moved[0] == 0.0 and moved[1] == 0, "縁に立っている間、リフトは上で止まったまま（いちばん下がった t=%.3f、動き出した音 %d 回）" % [moved[0], moved[1]])
	h.free_game(g)


## 縦坑 r16 の底の北の壁ぎわ（上の隙間から落ちた所）に立っていても、上り下りするリフトの板が体を突き抜けない（体はすっかり足場の下にあるので、頭の上で待つ）。
## 前はリフトの北の端（z=-1.6）が壁の面（z=-2.04）より 0.44 m 手前で、壁ぎわの体は運ぶ余裕（0.15 m）の内なので乗ったとみなされ、
## 体に重なる確かめを飛ばして板が体の中を上がり、ハルは 2.4 m 跳ね上がって落ちた
func test_r16_lift_bottom_wall_side() -> void:
	var main: Array = GameSim.CH1_ORDER.filter(func(f): return f != "ch1.shortcut_open")
	var flags: Array = main.slice(0, main.find("ch1.ordo_restarted") + 1) + ["ch1.r16.cleared"]
	for x in [0.0, 2.2]:
		var g := _game("ch1.r16", flags)
		await h.settle()
		var lift: Props.Mover = g.movers[0]
		g.player.teleport(Vector3(x, 0.02, -1.9), 0.0)
		var worst := [0.0, 0.0]
		await h.run(g, TestHelpers.seconds(18.0), func(_i):
			var p: Vector3 = g.player.pos
			worst[1] = maxf(worst[1], p.y)
			var top: float = lift.pos.y + lift.size.y
			if absf(p.x - lift.pos.x) < lift.size.x * 0.5 and top > p.y and lift.pos.y < p.y + Player.HEIGHT:
				worst[0] = maxf(worst[0], minf(top - p.y, p.y + Player.HEIGHT - lift.pos.y))
			return {})
		# 体はすっかり足場の下にあるので、下りてきたリフトはハルの頭の上で止まって待つ（どの足場とも同じ。どけば下りてきて乗れる）
		var head: float = g.player.pos.y + Player.HEIGHT
		h.expect(worst[0] < 0.05 and worst[1] < 0.1 and lift.pos.y > head and lift.pos.y < head + 0.2,
				"底の北の壁ぎわ（x=%.1f）：板が体に重ならず（いちばん深い重なり %.3f m、いちばん高い足元 %.2f m）、頭の上で待つ（板の下 %.2f）" % [x, worst[0], worst[1], lift.pos.y])
		# 横へどくとリフトは底まで下り、乗れば上まで運ばれる
		g.cam.yaw = PI * 0.5
		await h.run_until(g, TestHelpers.seconds(3.0), {"move_y": 1.0}, func(): return absf(g.player.pos.x) > 3.1)
		h.expect(await h.run_until(g, TestHelpers.seconds(6.0), {}, func(): return lift.t >= 1.0), "どくとリフトは底まで下りる（t=%.2f）" % lift.t)
		g.cam.yaw = -g.cam.yaw
		await h.run_until(g, TestHelpers.seconds(2.0), {"move_y": 1.0}, func(): return absf(g.player.pos.x) < 1.0)
		h.expect(await h.run_until(g, TestHelpers.seconds(12.0), {}, func(): return g.player.pos.y > 19.5 and g.player.grounded), "乗れば上まで運ばれる（y=%.2f）" % g.player.pos.y)
		h.free_game(g)


## どの部屋の目印・中継地点（体の足元）も、形の箱の中に埋まっていない（そこから出る・やられて戻ると、体が箱の中に入る）。
## 前は遺構 r08 の中継地点が柱の箱（1.2 m 角）の中にあった（生成の道具 tools/gen_ch1_ruins.py の r16 の from_r18 も上の足場の箱の中だった）
func test_markers_not_inside_boxes() -> void:
	var bad: Array = []
	var n := 0
	for fn in DirAccess.get_files_at("res://content/areas"):
		if not fn.ends_with(".json"):
			continue
		var area: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/areas/" + fn))
		for rid in area.get("rooms", {}):
			var r: Dictionary = area.rooms[rid]
			var pts: Array = []
			for k in r.get("markers", {}):
				if r.markers[k].has("pos"):
					pts.append([k, r.markers[k].pos])
			for c in r.get("checkpoints", []):
				if c.has("pos"):
					pts.append([c.id, c.pos])
			for pt in pts:
				n += 1
				var m := RoomGeo.v3(pt[1])
				for gm in r.get("geometry", []):
					if gm.get("t", "") != "box" or float(gm.get("yaw", 0.0)) != 0.0:
						continue
					var gp := RoomGeo.v3(gm.pos)
					var gs := RoomGeo.v3(gm.size)
					if absf(m.x - gp.x) < gs.x * 0.5 - 0.05 and absf(m.z - gp.z) < gs.z * 0.5 - 0.05 and gp.y + 0.05 < m.y + 0.5 and m.y + 0.5 < gp.y + gs.y:
						bad.append("%s %s %s（箱 %s %s）" % [fn, rid, pt[0], gm.pos, gm.size])
	h.expect(n > 100 and bad.is_empty(), "目印・中継地点 %d 個が箱の中に無い（%s）" % [n, bad])


## 動く足場の上面は、どちらの端でも、重なる所の床とぴったり同じ高さにならない（同じだと、スマホの描き方で床と縞になってちらつく）。
## 前は縦坑 r16 のリフトの上面が底の床と同じ高さ（y=0）で止まり、足場じゅうが横縞になった
func test_mover_tops_not_flush_with_floor() -> void:
	var main: Array = GameSim.CH1_ORDER.filter(func(f): return f != "ch1.shortcut_open")
	var bad: Array = []
	var n := 0
	for rid in ReachScan.CH1_STATES:
		for last in ["ch1.drive_powered", "ch1.ordo_restarted"]:
			var g := _game(rid, main.slice(0, main.find(last) + 1))
			await h.settle()
			var ex: Array[RID] = []
			for m in g.movers:
				ex.append(m.body.get_rid())
			for m in g.movers:
				for t in [0.0, 1.0]:
					n += 1
					var top: Vector3 = m.at_t(t) + Vector3(0, m.size.y, 0)
					for q in [Vector2(0, 0), Vector2(0.4, 0.4), Vector2(-0.4, 0.4), Vector2(0.4, -0.4), Vector2(-0.4, -0.4)]:
						var hit := g.phys.raycast(top + Vector3(m.size.x * q.x, 0.3, m.size.z * q.y), Vector3.DOWN, 0.6, Phys.TERRAIN, ex)
						if not hit.is_empty() and absf(hit.point.y - top.y) < 0.005:
							bad.append("%s %s 端 %.0f" % [rid, m.id, t])
							break
			h.free_game(g)
			await h.tree.physics_frame
	h.expect(n >= 12 and bad.is_empty(), "足場の端 %d か所が床と同じ高さで重ならない（重なる %s）" % [n, bad])


## 看板も "when"・"unless" で出し分ける：縦坑 r16 のリフトの看板は、再始動の前は「乗ると降りる」、後は「上り下りしている」の 1 枚だけ。
## 前は看板の描き方だけが when・unless を見ず、2 枚が同じ所に重なって読めなかった（PC・スマホとも）
func test_r16_signs_one_at_a_time() -> void:
	var main: Array = GameSim.CH1_ORDER.filter(func(f): return f != "ch1.shortcut_open")
	for after in [false, true]:
		var flags: Array = main.slice(0, main.find("ch1.ordo_restarted" if after else "ch1.drive_powered") + 1)
		var g := _game("ch1.r16", flags)
		await h.settle()
		var pv := PropsView.new()
		g.get_parent().add_child(pv)
		pv.build(g)
		var texts: Array = pv.find_children("*", "Label3D", true, false).map(func(lb): return (lb as Label3D).text).filter(func(t): return String(t).begins_with("リフト"))
		var want := "リフト（上り下りしている）" if after else "リフト（乗ると降りる）"
		h.expect(texts == [want], "再始動の%s：r16 のリフトの看板は「%s」の 1 枚だけ（%s）" % ["後" if after else "前", want, texts])
		h.free_game(g)


## 動く足場は敵の体もよける：乗っていない敵の体に重なる所へは動かず（敵がどくまで待つ）、乗っている敵は運ぶ。
## 前はハルの体だけを見ていたので、再始動の後に縦坑 r16 で上り下りするリフトが、底にいる敵を床の下へ押し込み
## （突撃型は床下 1.1 m を動き回り、当たりはするが狙いにくく、r16 の待ち伏せが倒しきれなくなった。盾型は世界の下へ落ちた）、縁にいた敵を持ち上げて落とした
func test_mover_spares_enemies() -> void:
	var main: Array = GameSim.CH1_ORDER.filter(func(f): return f != "ch1.shortcut_open")
	var flags: Array = main.slice(0, main.find("ch1.ordo_restarted") + 1) + ["ch1.r16.cleared"]
	for c in [["charger", Vector3(0, 0, 0.4)], ["sentry", Vector3(-1.8, 0, 2.0)], ["shield", Vector3(1.0, 0, -1.2)], ["mini", Vector3(2.3, 0, -1.8)]]:
		var g := _game("ch1.r16", flags)
		await h.settle()
		g.player.teleport(Vector3(0, 20.0, -4.0), 0.0)
		var lift: Props.Mover = g.movers[0]
		var e0 := g.add_enemy(c[0], c[1], 0.0)
		e0.passive = true
		await h.settle()
		var low := [100.0]
		var gap := [100.0]
		await h.run(g, TestHelpers.seconds(12.0), func(_i):
			low[0] = minf(low[0], e0.pos.y)
			gap[0] = minf(gap[0], lift.pos.y - (e0.pos.y + e0.body_size().y))
			return {})
		h.expect(low[0] > -0.05, "リフトの下の敵は床の下へ押し込まれない（%s：いちばん低い y=%.2f）" % [c[0], low[0]])
		h.expect(gap[0] > 0.0 and lift.t < 1.0, "リフトは敵の頭の上で止まって待つ（%s：すき間 %.2f m、t=%.2f）" % [c[0], gap[0], lift.t])
		# 敵がいなくなるとリフトは底まで下り、そこで乗った敵は上まで運ばれる
		e0.alive = false
		g.phys.remove(e0.body)
		h.expect(await h.run_until(g, TestHelpers.seconds(8.0), {}, func(): return lift.t >= 1.0), "敵がどくとリフトは底まで下りる（%s：t=%.2f）" % [c[0], lift.t])
		var rider := g.add_enemy(c[0], Vector3(0, 0, 0.4), 0.0)
		rider.passive = true
		await h.settle()
		var top := await h.run_until(g, TestHelpers.seconds(12.0), {}, func(): return lift.t <= 0.0)
		h.expect(top and rider.pos.y > 19.8 and lift.carries(rider.pos), "底でリフトに乗った敵は、上まで運ばれて乗ったまま（%s：y=%.2f）" % [c[0], rider.pos.y])
		h.free_game(g)


## キャラクターの体（足元 feet・半径 r・高さ ht のカプセル）が、部屋の形の箱（向きの無い "box"）にめり込んだいちばん深い量（m）
func _box_pen(g: GameSim, feet: Vector3, r: float, ht: float) -> float:
	var worst := 0.0
	for gm in g.room.get("geometry", []):
		if gm.get("t", "box") != "box" or float(gm.get("yaw", 0.0)) != 0.0:
			continue
		var half := RoomGeo.v3(gm.size) * 0.5
		var c := RoomGeo.v3(gm.pos) + Vector3(0, half.y, 0)
		for k in 5:
			var d := feet + Vector3(0, r + (ht - 2.0 * r) * k / 4.0, 0) - c
			var q := Vector3(absf(d.x) - half.x, absf(d.y) - half.y, absf(d.z) - half.z)
			var sd := Vector3(maxf(q.x, 0.0), maxf(q.y, 0.0), maxf(q.z, 0.0)).length() + minf(maxf(q.x, maxf(q.y, q.z)), 0.0)
			worst = maxf(worst, r - sd)
	return worst


## 敵の体に重なったハルも、敵も、壁・床の中へ押し込まれない（縦坑 r16 の底の、北の隠れた壁ぎわの北東・北西の角と、南東の角）。
## 重なった体をどう離すかは Phys.move_character（重なった体はその動きで数えず、壁で止まる動きで押し離す）。
## 前は突進中の突撃型（ハルの体をすり抜ける）がハルの中で止まると、次の動きで物理エンジンのめり込みの戻しがハルを壁・床を確かめずに押し出し、
## 薄い壁の箱の中・床の下（中が空の箱なので出られない）へ入れた（この調べで最大 0.23 m。全部屋の角を調べると最大 0.48 m）。打ち上げられた盾型も同じ
func test_overlap_never_pushes_into_corner() -> void:
	var main: Array = GameSim.CH1_ORDER.filter(func(f): return f != "ch1.shortcut_open")
	var flags: Array = main.slice(0, main.find("ch1.ordo_restarted") + 1) + ["ch1.r16.cleared"]
	# 北東・北西の角（北の隠れた壁 z=-2.04 と横の壁）と、南東の角（南の壁と柱）。南西の角には木箱がある
	var corners := [[Vector3(5.2, 0.02, -1.6), Vector3(1, 0, -1).normalized()], [Vector3(-5.2, 0.02, -1.6), Vector3(-1, 0, -1).normalized()],
		[Vector3(5.2, 0.02, 5.2), Vector3(1, 0, 1).normalized()]]
	var worst := [0.0, ""]
	for cn in corners:
		for kind in ["overlap", "charge", "shield"]:
			var g := _game("ch1.r16", flags)
			g.god_mode = false
			await h.settle()
			var p: Vector3 = cn[0]
			var dir: Vector3 = cn[1]
			var yaw := U.dir_to_yaw(dir.x, dir.z)
			g.player.teleport(p, yaw)
			g.cam.yaw = yaw
			g.player.hp = 9999.0
			await h.run(g, 2, {})
			var e: Enemy
			var input := {}
			match kind:
				"overlap":
					# 突撃型の体（半径 0.6 m）がハルの体に 0.5 m 重なったまま、ハルは角へ押し続ける
					e = g.add_enemy("charger", p - dir * 0.45, yaw)
					e.passive = true
					input = {"move_y": 1.0}
				"charge":
					e = g.add_enemy("charger", p - dir * 3.5, yaw)
					e.set("_charge_dir", dir)
					e.set_state("attack")
				"shield":
					g.player.teleport(Vector3(0, 20.0, -4.0), 0.0)
					e = g.add_enemy("shield", p - dir * 1.2 + Vector3(0, 0.03, 0), yaw)
					e.passive = true
			await h.settle()
			if kind == "shield":
				e.vel = dir * 3.0 + Vector3(0, 6.0, 0)
				e.set("_grounded", false)
			await h.run(g, 60, func(_i):
				var bs: Vector2 = e.body_size()
				var pens := [_box_pen(g, e.pos, bs.x, bs.y), 0.0 if kind == "shield" else _box_pen(g, g.player.pos, Player.RADIUS, Player.HEIGHT)]
				var low := -minf(e.pos.y, 0.0 if kind == "shield" else g.player.pos.y)
				var m := maxf(maxf(pens[0], pens[1]), low)
				if m > worst[0]:
					worst[0] = m
					worst[1] = "%s %s：%s y=%.2f・ハル y=%.2f（めり込み 敵 %.3f・ハル %.3f）" % [str(p), kind, e.kind, e.pos.y, g.player.pos.y, pens[0], pens[1]]
				return input)
			h.free_game(g)
	h.expect(worst[0] < 0.05, "重なった体・突進・打ち上げで、ハルも敵も壁・床の中へ入らない（いちばん深い %.3f m：%s）" % [worst[0], worst[1]])


## 狭い角（45 度に開いた壁の間・すき間）へ落ちた体は、宙に止まらずに床まで落ち、床を抜けない（隠し部屋 r14 の北西の角と、町の下段の門のわき）。
## 前は 2 つの壁の間で向きを変えるだけで落ちる分が進まず、0.2 秒ほど宙に止まって落ちる速さだけが増え、
## 壁から戻しきれずに重なったままの刻みに、床を 0.09〜0.14 m 抜けた（Phys.move_character の「2 つの壁の角」と Phys._pass_check）
func test_narrow_corner_falls_to_floor() -> void:
	# ハル：角の宙（足元の高さ 0.4 m）から、2 つの壁へ押し込みながら落とす
	for c in [[Vector3(-4.28, 0.4, -2.9), Vector3(-0.6, 0, -0.8)], [Vector3(-2.9, 0.4, -4.28), Vector3(-0.8, 0, -0.6)]]:
		var g := _game("ch1.r14", GameSim.CH1_ORDER)
		await h.settle()
		var dir: Vector3 = c[1]
		var yaw := U.dir_to_yaw(dir.x, dir.z)
		g.player.teleport(c[0], yaw)
		g.cam.yaw = yaw
		g.player.grounded = false
		g.player.vel = Vector3(dir.x * 4.0, -1.0, dir.z * 4.0)
		var st := [0, INF, 0]   # [床に着くまでの刻み, いちばん低い足元, 宙で止まった刻み]
		var last := [g.player.pos.y]
		await h.run(g, 40, func(i):
			var y: float = g.player.pos.y
			st[1] = minf(st[1], y)
			if not g.player.grounded:
				st[0] = i + 1
				if i > 2 and last[0] - y < 0.005:
					st[2] += 1
			last[0] = y
			return {"move_y": 1.0})
		h.expect(st[0] <= 20 and st[2] <= 2, "r14 の角 %s へ押し込みながら落ちても、宙で止まらずに床に着く（%d 刻み、宙で止まった %d 刻み）" % [str(c[0]), st[0], st[2]])
		h.expect(st[1] > -0.03, "r14 の角 %s で床を抜けない（いちばん低い足元 %.3f m）" % [str(c[0]), st[1]])
		h.free_game(g)
	# ハル：強い攻撃で角へ飛ばされる
	var g1 := _game("ch1.r14", GameSim.CH1_ORDER)
	g1.god_mode = false
	await h.settle()
	var d1 := Vector3(-0.40, 0, -0.92).normalized()
	g1.player.teleport(Vector3(-2.75, 0.02, -4.25), U.dir_to_yaw(d1.x, d1.z))
	await h.run(g1, 1, {})
	g1.player.take_damage(1, g1.player.pos - d1.rotated(Vector3.UP, 0.7), true)
	var low := [0.0]
	await h.run(g1, 45, func(_i):
		low[0] = minf(low[0], g1.player.pos.y)
		return {})
	h.expect(low[0] > -0.03, "r14 の角へ強い攻撃で飛ばされても床を抜けない（いちばん低い足元 %.3f m）" % low[0])
	h.free_game(g1)
	# 盾型：門のわきのすき間へ打ち上げられる
	var g2 := _game("ch1.lower", [])
	await h.settle()
	var d2 := Vector3(-0.88, 0, -0.48).normalized()
	var e := g2.add_enemy("shield", Vector3(-41.25, 0.05, 5.75) - d2 * 1.5, U.dir_to_yaw(d2.x, d2.z))
	e.passive = true
	await h.settle()
	e.vel = d2 * 3.0 + Vector3(0, 6.0, 0)
	e.set("_grounded", false)
	low[0] = 0.0
	await h.run(g2, 60, func(_i):
		low[0] = minf(low[0], e.pos.y)
		return {})
	h.expect(low[0] > -0.03, "町の下段の門のわきへ打ち上げられた盾型が床を抜けない（いちばん低い足元 %.3f m）" % low[0])
	h.free_game(g2)


## 角にいる敵は、重なっていたハルが跳んで離れた刻みに、ハルの前の場所から押されて壁・床へ入らない（r02 の角の突撃型）。
## 物理エンジンの中のハルの体は次の刻みまで前の場所にあり、前はそこからの押し出しで 1 刻みだけ 7 cm 入った（Phys._overlaps）
func test_leaving_player_does_not_push_enemy_into_corner() -> void:
	var worst := [0.0, ""]
	for v in [Vector3(2.4, 0.3, 7.8), Vector3(5.5, 0.3, 5.5), Vector3(7.8, 0.3, 2.4)]:
		for gap in [0.70, 0.74, 0.78]:
			var g := _game("ch1.r02", [])
			await h.settle()
			var e := g.add_enemy("charger", Vector3(-12.04, 0.0, -9.74), 0.0)
			e.passive = true
			g.player.teleport(Vector3(-8.0, 0.02, -6.0), 0.0)
			await h.run(g, 5, {})
			var away: Vector3 = Vector3(v.x, 0, v.z).normalized()
			g.player.teleport(e.pos + away * gap + Vector3(0, 0.55, 0), 0.0)
			g.player.grounded = false
			g.player.vel = v
			await h.settle()
			await h.run(g, 4, func(i):
				var bs: Vector2 = e.body_size()
				var m := maxf(_box_pen(g, e.pos, bs.x, bs.y), -e.pos.y)
				if m > worst[0]:
					worst[0] = m
					worst[1] = "ハルの速さ %s、離れ %.2f m、%d 刻み目、敵 %s" % [str(v), gap, i, str(e.pos)]
				return {})
			h.free_game(g)
	h.expect(worst[0] < 0.03, "跳んで離れるハルに押されて、角の突撃型が壁・床へ入らない（いちばん深い %.3f m：%s）" % worst)


## 入力なしで立っている体は動かない（ハルも敵も）：坂（訓練場の坂）・縁の外 4 cm までの立っていられる所（Player.GROUND_EDGE）・細いレール（r19）・
## 薄い板の縁（r05）。前は接地中の体の、めり込みの戻しの横ずれを打ち消さなかったので、坂を約 4 cm/s 滑り下り、縁の外 0〜3.9 cm に立つと 0.3〜3 秒で落ちた
func test_standing_never_creeps() -> void:
	# [部屋, 足元の位置, 足す箱（中心・半分の大きさ。無ければ空）, 説明]。縁は訓練場の床に置いた高さ 1 m の箱の東の縁
	var g0 := _game("ch1.training", [])
	var st: Vector3 = g0.marker(String(g0.room.get("playerStart", "start"))).pos
	h.free_game(g0)
	var cases := [["ch1.training", Vector3(0.0, -0.41, 27.01), [], "訓練場の坂"],
		["ch1.r19", Vector3(0.27, 0.06, 10.5), [], "r19 の細いレール"], ["ch1.r05", Vector3(-4.02, 0.05, 4.85), [], "r05 の薄い板"]]
	for d in [0.0, 0.01, 0.02, 0.03, 0.039]:
		cases.append(["ch1.training", st + Vector3(1.0 + d, 1.0, 2.0), [st + Vector3(0, 0.5, 2.0), Vector3(1.0, 0.5, 1.0)], "箱の縁の %.1f cm 外" % (d * 100.0)])
	for kind in ["haru", "shield", "charger"]:
		var bad: Array = []
		for c in cases:
			var g := _game(c[0], [])
			await h.settle()
			if not c[2].is_empty():
				g.phys.add_box(c[2][0], c[2][1], Phys.TERRAIN)
				await h.settle()
			var e: Enemy = null
			if kind == "haru":
				g.player.teleport(c[1] + Vector3(0, 0.02, 0), 0.0)
			else:
				g.player.teleport(c[1] + Vector3(-4.0, 0.02, 0) if c[2].is_empty() else st + Vector3(0, 0.02, -3.0), 0.0)
				e = g.add_enemy(kind, c[1] + Vector3(0, 0.02, 0), 0.0)
				e.passive = true
			# 落ち着いてから 5 秒
			await h.run(g, 20, {})
			var a: Vector3 = g.player.pos if e == null else e.pos
			await h.run(g, TestHelpers.seconds(5.0), {})
			var b: Vector3 = g.player.pos if e == null else e.pos
			if a.distance_to(b) > 0.01 or absf(a.y - c[1].y) > 0.1:
				bad.append("%s %s→%s" % [c[3], a.snapped(Vector3.ONE * 0.001), b.snapped(Vector3.ONE * 0.001)])
			h.free_game(g)
		h.expect(bad.is_empty(), "%s：立ったまま 5 秒動かない（動いた %s）" % [kind, bad])


## 縁の外 0〜3 cm の立っていられる所を縁に沿って歩いても、外へずれて落ちない。坂を横切って歩いても、下へずれない。
## 前は歩いている間も足元の床からの戻しの横の分が残り、縁の外 2 cm を歩くと約 1 秒で落ちた
func test_walking_along_edge_keeps_line() -> void:
	var g := _game("ch1.training", [])
	await h.settle()
	var st: Vector3 = g.marker(String(g.room.get("playerStart", "start"))).pos + Vector3(0, 5.0, 0)
	g.phys.add_box(st + Vector3(0, 0.5, 5.0), Vector3(1.0, 0.5, 8.0), Phys.TERRAIN)
	await h.settle()
	for c in [[st + Vector3(1.0, 1.02, -1.0), 0.5, 0.0], [st + Vector3(1.02, 1.02, -1.0), 0.25, 0.0], [st + Vector3(1.03, 1.02, -1.0), 1.0, 0.0],
			[Vector3(-3.0, -0.37, 27.01), 0.5, PI / 2]]:
		g.player.teleport(c[0], c[2])
		g.cam.yaw = c[2]
		await h.run(g, 20, {})
		var a: Vector3 = g.player.pos
		await h.run(g, 80, {"move_y": c[1]})
		var d: Vector3 = g.player.pos - a
		var side := d.x if c[2] == 0.0 else d.z
		h.expect(g.player.grounded and absf(side) < 0.01 and absf(d.y) < 0.02 and Vector2(d.x, d.z).length() > 1.0,
			"%s から倒し %.2f で歩く：横へずれない（ずれ %.3f m、高さの差 %.3f m、進んだ %.2f m）" % [c[0], c[1], side, d.y, Vector2(d.x, d.z).length()])
	h.free_game(g)


## 動く足場の縁の上（中心が縁のすぐ外まで）に立ったまま、端から端まで運ばれる（途中で外へずれて落ちない・足場を止めない）。ハルも敵も。
## 前は運ばれる間に刻みごとに外へずれ、縦坑 r16 のリフトで下りる途中に 20 m 下へ落ち、r12 のピストンの縁の敵はピストンを止めた。
## 上がる足場では、足場の当たりの形が次の刻みまで物理に届かず（GameSim._update_movers）、縁の外 1〜4 cm に立つといつも落ちた
func test_lift_edge_keeps_riders() -> void:
	var main: Array = GameSim.CH1_ORDER.filter(func(f): return f != "ch1.shortcut_open")
	var pre: Array = main.slice(0, main.find("ch1.drive_powered") + 1) + ["ch1.r16.cleared"]
	var post: Array = main.slice(0, main.find("ch1.ordo_restarted") + 1) + ["ch1.r16.cleared"]
	# [部屋, フラグ, 足場, 始まりの t, 縁の外の距離, 乗る体]。乗ると動く ride は足元が足場の上に来ないと動き出さないので、動き出した所から
	for c in [["ch1.r16", pre, "ch1.r16.lift", 0.02, 0.01, "haru"], ["ch1.r16", post, "ch1.r16.lift_powered", 1.0, 0.0, "haru"],
			["ch1.r16", post, "ch1.r16.lift_powered", 1.0, 0.03, "haru"], ["ch1.r12", post, "ch1.r12.p1", 0.0, 0.02, "haru"], ["ch1.r12", post, "ch1.r12.p1", 0.0, 0.0, "charger"], ["ch1.r12", post, "ch1.r12.p1", 1.0, 0.02, "shield"]]:
		var g := _game(c[0], c[1])
		await h.settle()
		var m: Props.Mover = g.movers.filter(func(x): return x.id == c[2])[0]
		m.t = c[3]
		m.pos = m.at_t(m.t)
		m.body.position = m.pos + Vector3(0, m.size.y * 0.5, 0)
		var goal := 0.0 if m.t >= 1.0 else 1.0
		m.dir = 1.0 if goal > 0.5 else -1.0
		m.hold = 0.3
		await h.settle()
		var top := m.pos + Vector3(m.size.x * 0.5 + float(c[4]), m.size.y + 0.02, 0.0)
		var e: Enemy = null
		if c[5] == "haru":
			g.player.teleport(top, 0.0)
		else:
			g.player.teleport(g.marker("from_r11").pos, 0.0)
			e = g.add_enemy(c[5], top, 0.0)
			e.passive = true
		var ticks := int((0.3 + m.length() / m.speed + 0.3) * 60.0)
		# 足場の上面からの足元の差のいちばん大きい所（前は上がる間じゅう、次の刻みまで足場の形が物理に届かず、1 刻み分沈んで乗った）
		var gap := [0.0]
		await h.run(g, ticks, func(i):
			if i > 10:
				gap[0] = maxf(gap[0], absf((g.player.pos.y if e == null else e.pos.y) - m.pos.y - m.size.y))
			return {})
		var at: Vector3 = g.player.pos if e == null else e.pos
		h.expect(absf(m.t - goal) < 0.001 and gap[0] < 0.03 and at.x - m.pos.x - m.size.x * 0.5 < 0.04,
			"%s の縁（外へ %.0f cm）に立つ %s が端まで運ばれる（t=%.2f、足場の上面との差は最大 %.3f m、縁から外へ %.3f m）" % [c[2], c[4] * 100.0, c[5], m.t,
				gap[0], at.x - m.pos.x - m.size.x * 0.5])
		h.free_game(g)


## 中心がぴったり同じ所に重なった体は、横へ反対の向きに離れる。前は 2 つとも上へ押し離したので、同じだけ上がり続けて（2.5 秒で 12 m）離れなかった
func test_same_spot_bodies_separate() -> void:
	for pair in [["haru", "charger"], ["charger", "shield"], ["shield", "shield"]]:
		for air in [false, true]:
			var g := _game("ch1.training", [])
			await h.settle()
			var p: Vector3 = g.marker(String(g.room.get("playerStart", "start"))).pos + Vector3(0, 1.0 if air else 0.02, 0)
			var bodies: Array = []
			for k in pair:
				if k == "haru":
					bodies.append(g.player)
					g.player.teleport(p, 0.0)
				else:
					var e := g.add_enemy(k, p, 0.0)
					e.passive = true
					bodies.append(e)
			if pair[0] != "haru":
				g.player.teleport(p + Vector3(0, 0, -6.0), 0.0)
			var hi := [0.0]
			await h.run(g, 60, func(_i):
				for b in bodies:
					hi[0] = maxf(hi[0], b.pos.y - p.y)
				return {})
			var d := U.hdist(bodies[0].pos, bodies[1].pos)
			h.expect(d > 0.7 and hi[0] < 0.1, "同じ所の %s と %s（%s）：横へ離れる（離れた距離 %.2f m、上がった高さ %.2f m）" % [pair[0], pair[1], "空中" if air else "床", d, hi[0]])
			h.free_game(g)


## 上り下りする足場（pingpong）は、縁の外の余裕（0.15 m）に掛かっただけで床に立っている体を持ち上げない（足場の角に載せない）。
## 足場の上（縁の外 4 cm まで：立っていられる所）の体は運ぶ。縁のそばの体に重なる間、上がる足場はその手前で待ち、どけば動く。
## 前は余裕に掛かった体も乗っているとみなして持ち上げたので、縦坑 r16 のリフトの南の縁（底の床の上）に立つと、ハルは角に載ったまま持ち上げられた（この調べで 0.22 m と 0.39 m）
func test_lift_edge_lifts_only_riders() -> void:
	var main: Array = GameSim.CH1_ORDER.filter(func(f): return f != "ch1.shortcut_open")
	var flags: Array = main.slice(0, main.find("ch1.ordo_restarted") + 1) + ["ch1.r16.cleared"]
	for c in [["縁の外 0.10 m（南）", Vector3(0.0, 0.03, 2.5), false], ["縁の外 0.05 m（南・東寄り）", Vector3(2.0, 0.03, 2.45), false],
			["縁の内 0.3 m（南）", Vector3(0.0, 0.03, 2.1), true]]:
		var g := _game("ch1.r16", flags)
		await h.settle()
		var lift: Props.Mover = g.movers[0]
		# リフトを底に置き、少し止めてから上がるようにする
		lift.t = 1.0
		lift.pos = lift.at_t(1.0)
		lift.body.position = lift.pos + Vector3(0, lift.size.y * 0.5, 0)
		lift.dir = -1.0
		lift.hold = 0.3
		await h.settle()
		var p: Vector3 = c[1]
		p.z = lift.pos.z + lift.size.z * 0.5 + (p.z - 2.4)
		g.player.teleport(p, 0.0)
		var hi := [0.0]
		await h.run(g, TestHelpers.seconds(3.0), func(_i):
			if not lift.carries(g.player.pos, Player.GROUND_EDGE):
				hi[0] = maxf(hi[0], g.player.pos.y)
			return {})
		if c[2]:
			h.expect(g.player.pos.y > 10.0 and lift.carries(g.player.pos, Player.GROUND_EDGE), "%s：リフトに乗っている体は運ばれる（y=%.2f）" % [c[0], g.player.pos.y])
		else:
			h.expect(hi[0] < 0.1 and g.player.grounded, "%s：床に立つ体は持ち上げられない（いちばん高い y=%.2f）" % [c[0], hi[0]])
			h.expect(lift.t > 0.97, "%s：体に重なる間、リフトは底で待つ（t=%.2f）" % [c[0], lift.t])
			# 南へどくとリフトは上がる
			g.cam.yaw = PI
			await h.run(g, 30, {"move_y": 1.0})
			h.expect(await h.run_until(g, TestHelpers.seconds(3.0), {}, func(): return lift.t < 0.8), "%s：どくとリフトは上がる（t=%.2f）" % [c[0], lift.t])
		h.free_game(g)


## 崩落床 r05 の崩落の自動保存：最後に書く保存は、B2 に落ちたフラグ（ch1.fell_to_b2）と新しい目的を持つ。
## 前は r06 に着いたときだけ保存し、フラグと目的はその約 3 秒後に付いたので、その間にアプリが終わると古い目的のまま再開した
func test_collapse_autosave_has_flag() -> void:
	var g := _game("ch1.r05", ["ch1.chores_started", "ch1.nico_rescued", "ch1.scolded", "ch1.debt_scene", "ch1.ordo_stopped", "ch1.got_spark"], true)
	for t in g.triggers:
		t.fired = false
	await h.settle()
	g.player.teleport(Vector3(0, 0, 3), 0.0)
	var saves: Array = []
	await h.run_until(g, 3000, func(i): return {"jump": (i % 6) < 3} if g.story.blocking() else {}, func():
		for e in g.drain_events():
			if e.type == "autosave":
				saves.append(g.to_save())
		return g.room_id == "ch1.r06" and g.flag("ch1.fell_to_b2") and not g.story.running_event())
	h.expect(g.room_id == "ch1.r06" and g.flag("ch1.fell_to_b2"), "床が崩れて r06 へ落ちる（%s）" % g.room_id)
	var last: Dictionary = saves.back() if not saves.is_empty() else {}
	h.expect(not last.is_empty() and last.room == "ch1.r06" and last.flags.has("ch1.fell_to_b2") and String(last.objective).contains("上には戻れない"),
			"最後の自動保存は r06・落ちたフラグ・新しい目的を持つ（%s）" % [{} if last.is_empty() else {"room": last.room, "objective": last.objective}])
	h.free_game(g)


## 部屋 rid の出口 exit_id が、今のフラグで通れるか（when・unless・lock）。ひびの壁（壊せる壁。フラグ broken.<id>）で閉じた出口は、
## ドリルを手にした後（ch1.drill_developed）なら、その部屋の壁を壊して通れるとみなす
func _exit_usable(g: GameSim, rid: String, exit_id: String) -> bool:
	for p in g.world.room(rid).get("props", []):
		if p.type == "exit" and p.id == exit_id:
			return _exit_ok(g, rid, p)
	h.expect(false, "出口 %s が %s に無い" % [exit_id, rid])
	return false


func _exit_ok(g: GameSim, rid: String, p: Dictionary) -> bool:
	if p.has("when") and not Cond.eval(p.when, g):
		return false
	if p.has("unless") and Cond.eval(p.unless, g):
		return false
	var lock = p.get("lock")
	if lock == null or Cond.eval(lock, g):
		return true
	if lock is String and String(lock).begins_with("broken.") and g.flag("ch1.drill_developed"):
		var bid := String(lock).substr(7)
		for b in g.world.room(rid).get("props", []):
			if b.type == "breakable" and b.id == bid:
				return true
	return false


## 出口だけをたどって、部屋 from（の目印 spawn）から行ける部屋（今のフラグで通れる出口だけ）。every は _exit_states と同じ
func _rooms_by_exits(g: GameSim, from: String, spawn := "start", every := false) -> Dictionary:
	var seen := {}
	var states: Dictionary = await _exit_states(g, from, spawn, every)
	for k in states:
		seen[states[k][0]] = true
	return seen


## 出口だけをたどって、部屋 from の目印 spawn から行ける所。"部屋|入った目印" → [部屋, 目印]。
## 閉じた扉（_closed_doors：ゲームと同じ開く決まり）のある部屋では、入った出口の目印から、扉を置いたまま形の調べ（ReachScan）で
## 行ける出口だけをたどる（_exits_reached）。every なら、扉の無い部屋も全部そうする（着いた目印に床が無い・途中の溝を越えられない所も見つかる。
## 部屋ごとの形の調べに時間がかかるので、決まった段階だけで使う）。every でなければ、扉の閉じていない部屋は目印を区別しない（"部屋|"）。
## 前は扉を見ず、閉じた禁足扉（町の下段）の奥の遺構 r01 も行けるとみなした
func _exit_states(g: GameSim, from: String, spawn := "start", every := false) -> Dictionary:
	var first := "%s|%s" % [from, spawn if every or not _closed_doors(g, from).is_empty() else ""]
	var states := {first: [from, spawn]}
	var q: Array = [[from, spawn]]
	while not q.is_empty():
		var st: Array = q.pop_front()
		var rid: String = st[0]
		var reach = await _exits_reached(g, rid, st[1], every)
		for p in g.world.room(rid).get("props", []):
			if p.type != "exit" or not _exit_ok(g, rid, p):
				continue
			if reach != null and not reach.has(p.id):
				continue
			var to: String = g.world.resolve(p.to, rid)
			var sp := String(p.get("spawn", "start"))
			var key := "%s|%s" % [to, sp if every or not _closed_doors(g, to).is_empty() else ""]
			if not states.has(key):
				states[key] = [to, sp]
				q.append([to, sp])
	return states


## 部屋 rid の扉のうち、今のフラグで閉じたままの扉の id（GameSim と同じ決まり：開いた扉のフラグ door.<id> か "open" なら開いている。
## 鍵の条件 lock が真なら、自動の扉（opens: auto）はひとりでに開き（GameSim._update_world_objects）、調べて開ける扉（interact。既定）は調べれば開く
## （GameSim._interact。片側からしか開けられない扉 side は、どちら側にいるか分からないので閉じたままとみなす）。
## opens がほかの値の扉は、ひとりでに開かず、調べても開かない（Props.Door.enabled）ので閉じている）
func _closed_doors(g: GameSim, rid: String) -> Array:
	var out: Array = []
	for p in g.world.room(rid).get("props", []):
		if p.type != "door" or g.flag("door." + String(p.id)) or bool(p.get("open", false)):
			continue
		var opens := String(p.get("opens", "interact"))
		if Cond.eval(p.get("lock"), g) and (opens == "auto" or (opens == "interact" and String(p.get("side", "any")) == "any")):
			continue
		out.append(String(p.id))
	return out


var _reach_cache := {}


## 部屋 rid に目印 spawn から入って、閉じた扉を置いたまま歩いて・跳んで行ける出口（出口の id → true）。
## 閉じた扉が無い部屋は null（どの出口へも行けるとみなす）。every なら、扉の無い部屋も調べる。
## 部屋・閉じた扉の組ごとに、どの目印からの結果もまとめて覚えておく（フラグで変わる足場・住人の違いは見ない。見たいときは _reach_cache を空にする）
func _exits_reached(g: GameSim, rid: String, spawn: String, every := false):
	var closed := _closed_doors(g, rid)
	if closed.is_empty() and not every:
		return null
	var key := "%s|%s" % [rid, ",".join(closed)]
	if not _reach_cache.has(key):
		var flags: Array = g.story.flags.keys().filter(func(k): return g.story.flags[k])
		if g.flag("ch1.drill_developed"):
			# ひびの壁は壊して通れる（_exit_ok と同じ）
			for b in g.world.room(rid).get("props", []):
				if b.type == "breakable":
					flags.append("broken." + String(b.id))
		var g2 := _game(rid, flags, true)
		for d in g2.doors.duplicate():
			if not closed.has(d.id):
				g2.open_door(d.id, false)
		await h.settle()
		var scan := ReachScan.new(g2, {"dash": g2.has_ability("dash")})
		scan.run()
		var by := {}
		for k in g2.geometry.markers:
			var out := {}
			if scan.restart(g2.marker(k).pos):
				for x in g2.exits:
					if scan.reaches_exit(x):
						out[x.id] = true
			by[k] = out
		h.free_game(g2)
		await h.tree.physics_frame
		_reach_cache[key] = by
	h.expect(_reach_cache[key].has(spawn), "%s に目印 %s がある" % [rid, spawn])
	return _reach_cache[key].get(spawn, {})


## 部屋 rid に、部屋 prev からの出口で入って（その出口の spawn の目印から）、部屋 next への出口（next が空なら位置 goal の近く）へ
## 歩いて・跳んで行けるか（形の調べ）
func _walks_through(flags: Array, prev: String, rid: String, next: String, goal = null) -> bool:
	var g := _game(rid, flags, true)
	await h.settle()
	var spawn := ""
	for p in g.world.room(prev).get("props", []):
		if p.type == "exit" and g.world.resolve(p.to, prev) == rid:
			spawn = String(p.get("spawn", "start"))
	var start: Vector3 = g.marker(spawn).pos
	var scan := ReachScan.new(g, {"dash": g.has_ability("dash"), "from": [start]})
	var res := scan.run()
	h.expect(res.no_floor.is_empty(), "%s の目印 %s の足元に床がある（%s）" % [rid, spawn, start])
	var ok := false
	if next == "":
		ok = scan.reaches_near(goal, 1.0)
	else:
		for x in g.exits:
			if x.to == next and scan.reaches_exit(x):
				ok = true
	h.free_game(g)
	await h.tree.physics_frame
	return ok

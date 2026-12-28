class_name Demo
extends Node
## 自動の見本：決まった入力でゲームを進め、場面ごとに画面を撮って終了する。
## 画面の確認と、起動から一通り遊べることの確認（通しのテスト）に使う。
## 起動 → ヤーナと会話 → 奥の部屋で戦闘 → 光刃 → ひび割れた壁をドリルで壊す
## → 試しの部屋（Arena）で 子番機・盾型・浮遊型・ボス「閂」（段階の移り変わり・核の露出・撃破）を順に確かめる
## 進み方はゲームの刻み（1/60 秒）で数える（描画が遅い環境でも同じ場面になるように）

var main
var out_dir: String
var _steps: Array = []
var _step := 0
var _tick := 0
var _cur := {}
var _pending_shot := ""
var _started := false
var _shooting := false
var failures: Array = []
var _seen := {}
## 通しの自動操作（--ch1_full）：Ch1Run が tick() で 1 刻みずつ入力を渡す
var _bot_active := false
var _bot_frame := {}
var _bot_consumed := false
var bot_ticks := 0
var shots_taken := 0
var _ui_shots := 0
## 何刻みごとに撮るか（1800 刻み = ゲーム内の 30 秒）
var bot_shot_every := 1800
signal bot_ticked
signal bot_shot_done


func _init(m, dir: String) -> void:
	main = m
	out_dir = dir


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	# 画面あり（xvfb など）のときは、撮る間だけ描く（描かない刻みは速く進む。通しの自動操作が現実的な時間で終わる）
	if DisplayServer.get_name() != "headless":
		RenderingServer.render_loop_enabled = false
	_steps = [
		# F2 の見た目の切り替え（行って戻る）
		{"ticks": 2, "setup": func(): main.toggle_haru()},
		{"ticks": 1, "check": func():
			return _check(main.haru_path.ends_with("haru_a.glb") and main.player_view.model != null, "ハルの見た目を切り替えられる")},
		{"ticks": 2, "setup": func(): main.toggle_haru()},
		{"ticks": 1, "check": func():
			return _check(main.haru_path.ends_with("haru_r.glb") and main.player_view.model != null, "元の見た目に戻せる")},
		{"ticks": 60, "input": {"move_y": 1.0}},
		{"ticks": 1, "shot": "02_run"},
		{"ticks": 2, "setup": func(): _stand(Vector3(1.95, 0, -4.5), Vector3(2.5, 0, -3))},
		{"ticks": 2, "input": {"jump": true}},
		{"ticks": 40, "input": {}},
		{"ticks": 1, "shot": "03_dialogue", "check": func(): return _check(not main.game.story.dialogue.is_empty(), "ヤーナとの会話が始まる")},
		# 会話が出ている間だけ送る（終わったあとに押すと、また話しかけてしまう）
		{"ticks": 600, "input_fn": func(i): return {"jump": i % 20 < 2 and not main.game.story.dialogue.is_empty()}},
		{"ticks": 1, "check": func(): return _check(main.game.has_item("special.drill"), "会話でドリルを受け取る")},
		{"ticks": 2, "setup": func(): _stand(Vector3(0, 0, 47), Vector3(0, 0, 56))},
		{"ticks": 30, "input": {}},
		{"ticks": 60, "input_fn": func(i): return {"lock_on": true, "fire": i % 10 < 5}},
		{"ticks": 1, "shot": "04_lock_on", "input": {"lock_on": true}, "check": func():
			return _check(main.game.lock_on.target != null, "ロックオンできる")},
		{"ticks": 120, "input_fn": func(i): return {"lock_on": true, "fire": i % 10 < 5}},
		{"ticks": 2, "setup": func(): _stand(Vector3(0, 0, 57.6), Vector3(0, 0, 60))},
		{"ticks": 13, "input_fn": func(i): return {"sword": i % 8 < 2}},
		{"ticks": 1, "shot": "05_slash"},
		{"ticks": 90, "input_fn": func(i): return {"sword": i % 8 < 2}},
		{"ticks": 2, "setup": func():
			# 番機が壁の前に入り込むとドリルが番機に当たるので、先に片付ける
			for e in main.game.enemies:
				main.game.damage_enemy(e, 9999.0, e.pos, {})
			_stand(Vector3(0, 0, 63.1), Vector3(0, 0, 64.5))},
		{"ticks": 40, "input": {}},
		{"ticks": 30, "input": {"special": true}},
		{"ticks": 1, "shot": "06_drill"},
		{"ticks": 60, "input": {"special": true}},
		{"ticks": 30, "input": {}},
		{"ticks": 1, "shot": "07_after_drill", "check": func(): return _check(main.game.breakables[0].broken, "ドリルで壁を壊せる")},
	]
	# 引数 --arena_only：試しの部屋の場面だけ（画面の確認を早く撮るため）
	if main.args.has("arena_only") or main.args.has("world_only") or main.args.has("ch1_shots") or main.args.has("ruins_shots") or main.args.has("ch1b_shots") or main.args.has("cp2d_shots") or main.args.has("pad_shots") or main.args.has("ui_shots") or main.args.has("town_shots") or main.args.has("town_audit") or main.args.has("nico_shots") or main.args.has("trude_shots") or main.args.has("shopkeeper_shots"):
		_steps.clear()
	if main.args.has("ch1_full"):
		_steps.clear()
	elif main.args.has("talk_cam_shots"):
		_steps.clear()
		_steps.append_array(_talk_cam_steps())
	elif main.args.has("letterbox_shots"):
		_steps.clear()
		_steps.append_array(_letterbox_steps())
	elif main.args.has("junker_shots"):
		_steps.clear()
		_steps.append_array(_junker_steps())
	elif main.args.has("townsfolk_shots"):
		_steps.clear()
		_steps.append_array(_townsfolk_steps())
	elif main.args.has("pad_shots"):
		_steps.append_array(_pad_steps())
	elif main.args.has("ui_shots"):
		_steps.append_array(_ui_steps())
	elif main.args.has("cp2d_shots"):
		_steps.clear()
		_steps.append_array(_cp2d_steps())
	elif main.args.has("ch1_shots"):
		_steps.append_array(_ch1_steps())
	elif main.args.has("ruins_shots"):
		_steps.append_array(_ruins_survey_steps())
	elif main.args.has("ch1b_shots"):
		_steps.append_array(_ch1b_steps())
	elif main.args.has("town_shots"):
		_steps.append_array(_town_steps())
	elif main.args.has("town_audit"):
		_steps.append_array(_audit_steps())
	elif main.args.has("nico_shots"):
		_steps.append_array(_nico_steps())
	elif main.args.has("trude_shots"):
		_steps.append_array(_trude_steps())
	elif main.args.has("shopkeeper_shots"):
		_steps.append_array(_shopkeeper_steps())
	else:
		if not main.args.has("world_only"):
			_steps.append_array(_arena_steps())
		_steps.append_array(_world_steps())
		_steps.append_array(_cp2d_steps())
		_steps.append_array(_pad_steps())
		_steps.append_array(_ui_steps())
	# --stage_shots：部屋の見た目（キット・飾り）の確認。--stage_view=<名前> で 1 つだけ（スマホの寸法の撮影用）
	if main.args.has("stage_shots"):
		_steps.clear()
		_steps.append_array(_stage_steps())
	# --vfx_shots：エフェクト（W2-09）の場面を撮る。--vfx_bench=r09,r15,r19,arena：戦闘の重い場面の描画の回数（scripts/debug/vfx_shots.gd）
	if main.args.has("vfx_shots") or main.args.has("vfx_bench"):
		_steps.clear()
		if main.args.has("vfx_shots"):
			_steps.append_array(VfxShots.steps(self))
		if main.args.has("vfx_bench"):
			_steps.append_array(VfxShots.bench_steps(self, Array(String(main.args.vfx_bench).split(",", false))))
	# --motion_shots：飾りの動き（揺れる布・落砂・蒸気）のコマ（scripts/debug/motion_shots.gd）
	if main.args.has("motion_shots"):
		_steps.clear()
		_steps.append_array(MotionShots.steps(self))
	# --nagomi_shots：ナゴミの背中のユニットへの着地のコマと静止画（scripts/debug/nagomi_shots.gd）
	if main.args.has("nagomi_shots"):
		_steps.clear()
		_steps.append_array(NagomiShots.steps(self))
	# --opening_shots：オープニングとオルドの停止の場面のこま（scripts/debug/opening_shots.gd）
	if main.args.has("opening_shots"):
		_steps.clear()
		_steps.append_array(OpeningShots.steps(self))
	# --blackout_shots：停電の夜の町の見た目と、再始動の歓声で灯が戻るところ（scripts/debug/blackout_shots.gd）
	if main.args.has("blackout_shots"):
		_steps.clear()
		_steps.append_array(BlackoutShots.steps(self))
	# --haru_motion_shots：ハルの髪・ポーチの揺れと足の接地の前と後（scripts/debug/haru_motion_shots.gd）
	if main.args.has("haru_motion_shots"):
		_steps.clear()
		_steps.append_array(HaruMotionShots.steps(self))
	# --haru_secondary_bench：混んだ町の部屋で、2 次の動きを切った・入れたの 1 こまの時間を比べる
	if main.args.has("haru_secondary_bench"):
		_steps.clear()
		_steps.append_array(HaruMotionShots.bench_steps(self))
	# --steps_shots：オルドの足音で揺れる灯・布・砂ぼこりのコマと、設定の「画面の揺れ」（scripts/debug/steps_shots.gd）
	if main.args.has("steps_shots"):
		_steps.clear()
		_steps.append_array(StepsShots.steps(self))
	# --haru_play_shots：ハルのモデルの比べ（ゲームのカメラでの動作・顔の表情・フレームの段・会話のカメラ・ナゴミ）（scripts/debug/haru_play_shots.gd）
	if main.args.has("haru_play_shots"):
		_steps.clear()
		_steps.append_array(HaruPlayShots.steps(self))
	if not main.args.has("ch1_full"):
		_steps.append({"ticks": 1, "done": true})
	# --bk_kit・--bk_props：BlenderKit の素材の比べ（scripts/debug/bk_test.gd）。引数が無ければ何もしない
	BkTest.wrap(self)


## 試しの部屋の見本：新しい試合を始め、決まった場面を作って確かめる（やられないように god_mode）
func _arena_start(kind: String) -> void:
	main.load_arena(kind)
	main.game.god_mode = true
	_seen.clear()


## 世界と進行の見本（動作確認用の小エリア sample）：鍵つきの扉・宝箱・動力の仕掛け・部屋の移動・セーブからの復帰
func _world_steps() -> Array:
	var shoot := func(target: Vector3):
		main.game.spawn_player_shot({"origin": target + Vector3(0, 0, -6), "dir": Vector3(0, 0, 1), "speed": 40.0, "range": 30.0, "damage": 5.0, "radius": 0.2, "pierce": false, "kind": "normal"})
	return [
		{"ticks": 2, "setup": func():
			main.arena_kind = ""
			main.args["room"] = "sample.hub"
			main.start_game(null)
			main.game.god_mode = true
			_stand(Vector3(-6.4, 0, 8), Vector3(-8, 0, 8))},
		{"ticks": 20, "input": {}},
		{"ticks": 1, "shot": "20_world_hub", "input": {}},
		{"ticks": 2, "input": {"jump": true}},
		{"ticks": 2, "input": {}},
		{"ticks": 1, "check": func(): return _check(main.game.has_item("key.sample") and main.game.flag("chest.sample.key_chest"), "宝箱から鍵が手に入る（開けたことが記録される）")},
		{"ticks": 2, "setup": func(): _stand(Vector3(0, 0, 10.4), Vector3(0, 0, 13))},
		{"ticks": 20, "input": {}},
		{"ticks": 2, "input": {"jump": true}},
		{"ticks": 40, "input": {}},
		{"ticks": 1, "shot": "21_world_door", "check": func(): return _check(main.game.doors[0].is_open, "鍵で施錠された扉が開く")},
		{"ticks": 150, "input": {"move_y": 1.0}},
		{"ticks": 20, "input": {}},
		{"ticks": 1, "shot": "22_world_vault", "check": func(): return _check(main.game.room_id == "sample.vault", "開いた扉の奥の部屋に移る")},
		{"ticks": 2, "setup": func(): main.game.go_to("gym", "from_hub")},
		{"ticks": 30, "input": {}},
		{"ticks": 1, "shot": "23_world_gym", "check": func(): return _check(main.game.room_id == "sample.gym", "別の部屋へ移れる")},
		{"ticks": 2, "setup": func():
			shoot.call(Vector3(-6, 1.5, 12))
			shoot.call(Vector3(6, 1.5, 12))},
		{"ticks": 20, "input": {}},
		{"ticks": 1, "check": func(): return _check(main.game.flag("switch.s1") and main.game.flag("switch.s2"), "動力の球を撃つと動力が通る")},
		{"ticks": 2, "setup": func(): _stand(Vector3(0, 0.5, 9), Vector3(0, 0, 16))},
		{"ticks": 150, "input": {}},
		{"ticks": 1, "shot": "24_world_lift", "check": func(): return _check(main.game.player.pos.y > 3.5, "上がる足場がハルを運ぶ")},
		{"ticks": 2, "setup": func():
			var save = JSON.parse_string(JSON.stringify(main.game.to_save()))
			main.start_game(save)},
		{"ticks": 20, "input": {}},
		{"ticks": 1, "check": func():
			return _check(main.game.room_id == "sample.gym" and main.game.flag("switch.s1") and main.game.movers[0].pos.y > 3.9, "セーブから復帰すると部屋・フラグ・足場の状態が戻る")},
	]


## ニコ（nico.glb）の場面の確認（--nico_shots）：訓練場で待つ・話す・走り去る、遺構 B1（ch1.r01）の救出
## （怖がってしゃがむ → 子番機 → 倒すと立って話す）、下段の家の前、ビー玉を返す会話
func _nico_steps() -> Array:
	var go := func(room: String, at: Vector3, look: Vector3, flags: Array):
		var g: GameSim = main.game
		g.god_mode = true
		for f in flags:
			g.set_flag(f)
		g.load_room(room, "start")
		for t in g.triggers:
			if not String(t.id).ends_with(".nico"):
				t.fired = true
		_stand(at, look)
	var skip := func(n: int):
		for i in n:
			if main.game.story.blocking():
				main.game.story.confirm()
	# 会話を次の行へ（文字の出きっていない行は、1 回目の決定で出しきる）
	var next_line := func():
		var d: Dictionary = main.game.story.dialogue
		var i0: int = int(d.get("index", -1))
		for k in 4:
			if main.game.story.dialogue.is_empty() or int(main.game.story.dialogue.get("index", -1)) != i0:
				break
			main.game.story.confirm()
	var has_nico := func() -> bool: return main.game.npcs.any(func(n): return n.id == "npc_nico")
	var info := func() -> Dictionary: return main.props_view._npc_models.get("npc_nico", {})
	var clip := func() -> String: return String(info.call().get("clip", ""))
	var expr := func() -> int: return int(info.call().get("expr", -1))
	var day := ["ch1.opening_done", "ch1.chores_started", "ch1.t_move", "trigger.ch1.training.start"]
	return [
		# 始まりの場面（夜明けの砂漠）を送る（_ch1_steps と同じ）
		{"ticks": 230, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 60, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 2, "setup": func(): go.call("ch1.training", Vector3(4.7, 0, 35.2), Vector3(4.7, 0, 40), day)},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "nico_01_training", "input": {}, "check": func():
			return _check(has_nico.call() and not info.call().is_empty() and clip.call() == "idle", "訓練場にニコのモデルが立つ（%s）" % clip.call())},
		{"ticks": 2, "setup": func(): main.game.story.start_dialogue("ch1.nico.training")},
		{"ticks": 100, "input": {}},
		{"ticks": 1, "shot": "nico_02_training_talk", "input": {}, "check": func():
			return _check(expr.call() == 1, "ニコの笑顔（smile → 区画 1、%d）" % expr.call())},
		{"ticks": 2, "setup": func(): skip.call(10)},
		{"ticks": 20, "input": {}},
		# 走り去る：会話の 2 行目（laugh）→ 会話を閉じると remove → 走ってから消える
		{"ticks": 2, "setup": func(): main.game.story.start_event("ch1.nico_run")},
		{"ticks": 100, "input": {}},
		{"ticks": 2, "setup": func(): next_line.call()},
		{"ticks": 60, "input": {}},
		{"ticks": 1, "shot": "nico_03_run_talk", "input": {}, "check": func():
			return _check(expr.call() == 1, "「べーっ」の前の笑い（laugh → 区画 1、%d）" % expr.call())},
		{"ticks": 2, "setup": func(): skip.call(40)},
		{"ticks": 22, "input": {}},
		{"ticks": 1, "shot": "nico_04_run_off", "input": {}, "check": func():
			return _check(not has_nico.call() and clip.call() == "run", "ニコは走って去る（%s）" % clip.call())},
		{"ticks": 90, "input": {}},
		{"ticks": 1, "check": func():
			return _check(not main.props_view._npcs["npc_nico"].visible, "走り去ったニコは見えなくなる")},
		{"ticks": 2, "setup": func(): skip.call(40)},
		# 遺構 B1：怖がってしゃがむ → 会話（驚き）→ 子番機 → 倒すと立って話す
		{"ticks": 2, "setup": func(): go.call("ch1.r01", Vector3(4.3, 0, 6.5), Vector3(4.3, 0, 12), ["ch1.nico_ran"])},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "nico_05_r01_cower", "input": {}, "check": func():
			return _check(clip.call() == "cower", "遺構 B1 のニコは怖がってしゃがむ（%s）" % clip.call())},
		{"ticks": 2, "setup": func(): _stand(Vector3(0, 0, -6), Vector3(6, 0, 9))},
		{"ticks": 20, "input": {}},
		{"ticks": 2, "setup": func(): _stand(Vector3(4.3, 0, 6.5), Vector3(4.3, 0, 12))},
		{"ticks": 100, "input": {}},
		{"ticks": 1, "shot": "nico_06_r01_talk", "input": {}, "check": func():
			return _check(expr.call() == 2 and clip.call() == "cower", "救出の会話：驚いた顔でしゃがむ（%d、%s）" % [expr.call(), clip.call()])},
		{"ticks": 2, "setup": func(): skip.call(40)},
		{"ticks": 2, "setup": func(): _stand(Vector3(1.8, 0, 1.6), Vector3(2.4, 0, 9))},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "nico_07_r01_fight", "input": {}, "check": func():
			return _check(not main.game.enemies.is_empty() and clip.call() == "cower", "子番機のいる間はしゃがむ（%s）" % clip.call())},
		{"ticks": 2, "setup": func():
			for e in main.game.enemies:
				main.game.damage_enemy(e, 9999.0, e.pos, {})
			_stand(Vector3(4.3, 0, 6.5), Vector3(4.3, 0, 12))},
		{"ticks": 120, "input": {}},
		{"ticks": 2, "setup": func(): next_line.call()},
		{"ticks": 80, "input": {}},
		{"ticks": 1, "shot": "nico_08_r01_saved", "input": {}, "check": func():
			return _check(clip.call() == "idle" and main.game.story.dialogue.get("who", "") == "ニコ",
				"子番機を倒すと立って話す（%s、%s）" % [clip.call(), main.game.story.dialogue.get("who", "")])},
		{"ticks": 2, "setup": func(): skip.call(40)},
		{"ticks": 60, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(40)},
		{"ticks": 30, "input": {}},
		# 下段の家の前・ビー玉を返す会話（2 行目がニコの笑い）
		{"ticks": 2, "setup": func(): go.call("ch1.lower", Vector3(12.7, 0, 0.9), Vector3(12.7, 0, 6), ["ch1.nico_rescued"])},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "nico_09_lower", "input": {}, "check": func():
			return _check(has_nico.call() and clip.call() == "idle", "下段の家の前にニコがいる（%s）" % clip.call())},
		{"ticks": 2, "setup": func():
			main.game.give_item("quest.marble")
			main.game.story.start_dialogue("ch1.nico.found")},
		{"ticks": 100, "input": {}},
		{"ticks": 2, "setup": func(): next_line.call()},
		{"ticks": 80, "input": {}},
		{"ticks": 1, "shot": "nico_10_marble", "input": {}, "check": func():
			return _check(expr.call() == 1, "ビー玉を返すとニコが笑う（laugh → 区画 1、%d）" % expr.call())},
		{"ticks": 2, "setup": func(): skip.call(10)},
	]


## トルーデ（trude.glb）の場面の確認（--trude_shots）：町長の家（オルドが止まる前）と中段の広場の壇（止まったあと）。
## 杖をついて待つ（idle）、会話の表情（通常 0・怒り 3・笑み 1。ch1.plaza の話し手「トルーデ」も名札「町長トルーデ」の顔を変える）
func _trude_steps() -> Array:
	var go := func(room: String, spawn: String, at: Vector3, look: Vector3, flags: Array):
		var g: GameSim = main.game
		g.god_mode = true
		for f in flags:
			g.set_flag(f)
		g.load_room(room, spawn)
		for t in g.triggers:
			t.fired = true
		_stand(at, look)
	var skip := func(n: int):
		for i in n:
			if main.game.story.blocking():
				main.game.story.confirm()
	var info := func() -> Dictionary: return main.props_view._npc_models.get("npc_trude", {})
	var clip := func() -> String: return String(info.call().get("clip", ""))
	var expr := func() -> int: return int(info.call().get("expr", -1))
	var here := func() -> bool: return main.game.npcs.any(func(n): return n.id == "npc_trude") and not info.call().is_empty()
	var talk := func(id: String, shot: String, want: int) -> Array:
		return [
			{"ticks": 2, "setup": func(): main.game.story.start_dialogue(id)},
			{"ticks": 100, "input": {}},
			{"ticks": 1, "shot": shot, "input": {}, "check": func():
				return _check(expr.call() == want and clip.call() == "idle", "%s：トルーデの顔の区画 %d（%d、%s）" % [id, want, expr.call(), clip.call()])},
			{"ticks": 2, "setup": func(): skip.call(40)},
			{"ticks": 20, "input": {}}]
	var day := ["ch1.opening_done", "ch1.chores_started", "ch1.t_move", "trigger.ch1.training.start"]
	var steps := [
		{"ticks": 230, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 60, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 2, "setup": func(): go.call("ch1.mayor", "from_upper", Vector3(0.85, 0, 1.15), Vector3(1.55, 0, 3.6), day)},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "trude_01_house", "input": {}, "check": func():
			return _check(here.call() and clip.call() == "idle", "町長の家にトルーデのモデルが立つ（%s）" % clip.call())},
	]
	steps.append_array(talk.call("ch1.trude_house.day", "trude_02_house_talk", 0))
	steps.append_array([
		{"ticks": 2, "setup": func(): go.call("ch1.mid", "start", Vector3(0.9, 0, 6.6), Vector3(1.9, 0.8, 9.6), ["ch1.ordo_stopped"])},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "trude_03_plaza", "input": {}, "check": func():
			return _check(here.call() and clip.call() == "idle", "中段の広場の壇にトルーデが立つ（%s）" % clip.call())},
	])
	steps.append_array(talk.call("ch1.plaza", "trude_04_plaza_angry", 3))
	steps.append_array(talk.call("ch1.trude.plaza_after", "trude_05_plaza_smirk", 1))
	return steps


## 雑貨屋の店主（shopkeeper.glb）の確認（--shopkeeper_shots）：中段の雑貨屋の前に立つ（待機）・話す（笑顔の区画）
func _shopkeeper_steps() -> Array:
	var skip := func(n: int):
		for i in n:
			if main.game.story.blocking():
				main.game.story.confirm()
	var info := func() -> Dictionary: return main.props_view._npc_models.get("npc_shopkeeper", {})
	var clip := func() -> String: return String(info.call().get("clip", ""))
	var expr := func() -> int: return int(info.call().get("expr", -1))
	var go := func(at: Vector3, look: Vector3):
		var g: GameSim = main.game
		g.god_mode = true
		for f in ["ch1.opening_done", "ch1.chores_started", "ch1.t_move"]:
			g.set_flag(f)
		g.load_room("ch1.mid", "start")
		for t in g.triggers:
			t.fired = true
		_stand(at, look)
	return [
		{"ticks": 230, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 60, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		# ハルを店の台の前、店主の正面から少し横へ（ハルの体で店主が隠れないように）
		{"ticks": 2, "setup": func(): go.call(Vector3(25.3, 0, 2.7), Vector3(24.1, 0, 5))},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "shopkeeper_01_store", "input": {}, "check": func():
			return _check(not info.call().is_empty() and clip.call() == "idle", "雑貨屋の前に店主のモデルが立つ（%s）" % clip.call())},
		{"ticks": 2, "setup": func(): main.game.story.start_dialogue("ch1.shopkeeper.day")},
		{"ticks": 100, "input": {}},
		{"ticks": 1, "shot": "shopkeeper_02_talk", "input": {}, "check": func():
			return _check(expr.call() == 3, "店主の笑顔（smile → 区画 3、%d）" % expr.call())},
		{"ticks": 2, "setup": func(): skip.call(10)},
		{"ticks": 30, "input": {}},
		{"ticks": 1, "shot": "shopkeeper_03_after", "input": {}, "check": func():
			return _check(expr.call() == 0, "会話のあとは通常の顔（区画 0、%d）" % expr.call())},
	]


## 町の住人 8 人（townsfolk のキット、tf_*.glb）の確認（--townsfolk_shots）：中段の混んだ場面の描画の数を出してから、
## 8 人をそれぞれの部屋で正面の少し横から撮り、モデルが立って待機（idle）していることを確かめる
func _townsfolk_steps() -> Array:
	var skip := func(n: int):
		for i in n:
			if main.game.story.blocking():
				main.game.story.confirm()
	var info := func(id: String) -> Dictionary: return main.props_view._npc_models.get(id, {})
	var flags := ["ch1.opening_done", "ch1.chores_started", "ch1.t_move", "ch1.ordo_stopped"]
	var go := func(room: String):
		var g: GameSim = main.game
		g.god_mode = true
		for f in flags:
			g.set_flag(f)
		g.load_room(room, "")
		for t in g.triggers:
			t.fired = true
	# 住人の正面（side 度だけ横へ回した向き）2.6m・横 1.6m に立って、住人のほうを見る（カメラはハルの後ろ。住人はハルの横に、
	# 顔をこちらへ向けて写る）。洗濯物・店の台・手すりで隠れる住人は横から
	var face := func(id: String, side: float, lat: float):
		for n in main.game.npcs:
			if n.id == id:
				var a: float = n.yaw + side * U.DEG
				var fwd := Vector3(sin(a), 0, cos(a))
				var right := Vector3(cos(a), 0, -sin(a))
				var at: Vector3 = n.pos + fwd * 2.6 + right * lat
				_stand(Vector3(at.x, n.pos.y, at.z), Vector3(at.x, n.pos.y, at.z) - fwd * 5.0 - right * lat * 0.4)
				main.game.cam.pitch = 8.0 * U.DEG
				main.snap_views()
	var steps := [
		{"ticks": 230, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 60, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		# 中段の広場（オルドが止まったあと：住人 7 人のうち町の住人 3 人）。描画の数は撮った絵の数
		{"ticks": 2, "setup": func():
			go.call("ch1.mid")
			_stand(Vector3(3, 0, -9), Vector3(4, 0, 6))
			main.game.cam.pitch = 14.0 * U.DEG
			main.snap_views()},
		{"ticks": 40, "input": {}},
		{"ticks": 1, "shot": "townsfolk_00_busy", "input": {}, "check": func():
			var ok: bool = ["npc_domi", "npc_tobi", "npc_woman"].all(func(i): return not info.call(i).is_empty())
			return _check(ok, "中段の広場に町の住人のモデルが 3 人（ドミ・トビ・ミナ婆）"),
			"after": func(): print("描画 townsfolk_00_busy：draw %d・物 %d・三角形 %d" % [
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])},
	]
	var people := [["npc_martha", "ch1.lower", 60.0], ["npc_gen", "ch1.lower", 0.0], ["npc_domi", "ch1.mid", 100.0, 1.6],
		["npc_tobi", "ch1.mid", 0.0], ["npc_woman", "ch1.mid", 0.0], ["npc_lookout", "ch1.upper", 80.0],
		["npc_clerk", "ch1.upper", 0.0], ["npc_rita", "ch1.guild", 0.0]]
	for i in people.size():
		var id: String = people[i][0]
		var room: String = people[i][1]
		var side: float = people[i][2]
		var lat: float = people[i][3] if people[i].size() > 3 else 1.6
		steps.append({"ticks": 2, "setup": func():
			if main.game.room_id != room:
				go.call(room)
			face.call(id, side, lat)})
		steps.append({"ticks": 40, "input": {}})
		steps.append({"ticks": 1, "shot": "townsfolk_%02d_%s" % [i + 1, id.trim_prefix("npc_")], "input": {}, "check": func():
			var clip := String(info.call(id).get("clip", ""))
			return _check(not info.call(id).is_empty() and clip == "idle", "%s（%s）のモデルが立って待機している（%s）" % [id, room, clip])})
	return steps


## 第 1 章 前半の画面の確認（--ch1_shots）：町の 3 段・訓練場・ニコの戦闘・夜の町・ヤーナが銃を渡す場面
func _ch1_steps() -> Array:
	var go := func(room: String, spawn: String, at: Vector3, look: Vector3, flags: Array = []):
		var g: GameSim = main.game
		g.god_mode = true
		for f in flags:
			g.set_flag(f)
		g.load_room(room, spawn)
		_stand(at, look)
	# 会話を決定ボタンで送る代わりに、直接送る（撮影を速くするため）。n 回
	var skip := func(n: int):
		for i in n:
			if main.game.story.blocking():
				main.game.story.confirm()
	var night := ["ch1.night", "ch1.ordo_stopped", "ch1.scolded", "ch1.debt_scene", "ch1.nico_rescued"]
	return [
		{"ticks": 230, "input": {}},
		{"ticks": 1, "shot": "ch1_01_opening", "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 60, "input": {}},
		{"ticks": 1, "check": func(): return _check(main.game.room_id == "ch1.training" and main.game.flag("ch1.opening_done"), "オープニングのあと訓練場へ")},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 2, "setup": func():
			go.call("ch1.training", "start", Vector3(0, 0, -6), Vector3(0, 0, 30), ["ch1.chores_started", "ch1.t_move", "trigger.ch1.training.start"])
			main.hud.set_hint({"kb": "Space でジャンプ（長押しで高く）　② の段に登ってみよう", "pad": "", "touch": ""})},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "ch1_02_training", "input": {}},
		{"ticks": 2, "setup": func():
			main.hud.set_hint("")
			go.call("ch1.lower", "start", Vector3(-14, 0, -9), Vector3(14, 0, 8))},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "ch1_03_lower", "input": {}},
		{"ticks": 2, "setup": func(): go.call("ch1.mid", "start", Vector3(-6, 0, -9), Vector3(10, 0, 8))},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "ch1_04_mid", "input": {}},
		{"ticks": 2, "setup": func(): go.call("ch1.upper", "start", Vector3(-6, 0, -9), Vector3(4, 0, 18))},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "ch1_05_upper", "input": {}},
		{"ticks": 2, "setup": func(): go.call("ch1.r01", "from_town", Vector3(0, 0, -6), Vector3(0, 0, 8), ["ch1.nico_ran", "ch1.chores_started"])},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "ch1_06_nico_dialogue", "input": {}},
		{"ticks": 2, "setup": func(): skip.call(8)},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "ch1_07_nico_fight", "check": func(): return _check(not main.game.enemies.is_empty() and main.game.enemies[0].kind == "mini", "ニコの救出で子番機が出る")},
		{"ticks": 2, "setup": func():
			for e in main.game.enemies:
				main.game.damage_enemy(e, 9999.0, e.pos, {})},
		{"ticks": 60, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 40, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 60, "input": {}},
		{"ticks": 1, "check": func(): return _check(main.game.flag("ch1.nico_rescued") and main.game.room_id == "ch1.lower", "ニコを救出して町へ戻る")},
		{"ticks": 2, "setup": func(): go.call("ch1.mid", "start", Vector3(-2, 0, -4), Vector3(0, 0, 8), night)},
		{"ticks": 70, "input": {"move_y": 1.0}},
		{"ticks": 2, "setup": func(): skip.call(4)},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "ch1_08_night_plaza", "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 60, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 2, "setup": func(): _stand(Vector3(20, 0, -2), Vector3(28, 0, 8))},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "ch1_09_night_market", "input": {}},
		{"ticks": 2, "setup": func():
			go.call("ch1.lower", "start", Vector3(-26, 0, 0), Vector3(-45, 0, 0), night + ["ch1.plaza_done"])
			main.game.player.teleport(Vector3(-33, 0, 0), 4.71)},
		{"ticks": 50, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(12)},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "ch1_10_yana_gun", "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 90, "input": {}},
		{"ticks": 1, "shot": "ch1_11_gate_open", "check": func(): return _check(main.game.flag("ch1.got_spark") and main.game.has_item("weapon.spark"), "ヤーナから父の銃を受け取る")},
	]


## 町の見た目の確認（--town_shots。中段の広場と市場を昼と停止の夜に、いくつかの向きから撮る。イベントは走らせない）
## --town_view=<名前> で 1 つの向きだけ（スマホの寸法の撮影用）
func _town_steps() -> Array:
	# [名前, 立つ所, 見る所, 見下ろす角度（度）]
	var views := [
		["plaza", Vector3(0, 0, -9), Vector3(0, 0, 8), 14.0],
		["market", Vector3(17, 0, -2), Vector3(32, 0, 6), 12.0],
		["west", Vector3(-6, 0, -5), Vector3(-30, 0, 6), 12.0],
		["edge", Vector3(-20, 0, -12.5), Vector3(-34, 0, -30), 22.0],
		["side", Vector3(-44, 0, -4), Vector3(-70, 0, -14), 16.0],
		["high", Vector3(0, 5, 29), Vector3(0, 0, 0), 30.0],
		["stall", Vector3(22, 0, -1.5), Vector3(26, 0, 6), 6.0],
		["workshop", Vector3(-31, 0, -4.5), Vector3(-35, 0, 6), 4.0],
		["overlook", Vector3(-46.6, 0, 6), Vector3(-80, 0, 0), 32.0],
	]
	if main.args.has("town_view"):
		views = views.filter(func(v): return v[0] == main.args["town_view"])
	var night := ["ch1.night", "ch1.ordo_stopped", "ch1.scolded", "ch1.debt_scene", "ch1.nico_rescued", "ch1.plaza_done"]
	var steps := []
	for state in ["day", "night"]:
		for v in views:
			steps.append({"ticks": 2, "setup": func():
				var g: GameSim = main.game
				g.god_mode = true
				for f in night:
					g.set_flag(f, state == "night")
				g.load_room("ch1.mid", "start")
				for t in g.triggers:
					t.fired = true
				_stand(v[1], v[2])
				g.cam.pitch = float(v[3]) * U.DEG
				main.snap_views()})
			steps.append({"ticks": 40, "input": {}})
			steps.append({"ticks": 1, "shot": "town_%s_%s" % [state, v[0]], "input": {}, "check": func():
				print("描画 town_%s_%s：draw %d・物 %d・三角形 %d" % [state, v[0],
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
				var missing: Array = main.level.get_meta("missing_parts", [])
				return _check(missing.is_empty(), "町の飾りの部品がそろっている（%s）" % [missing])})
	return steps


## 町・遺構の見た目の点検（--town_audit）：部屋を多くの向きから撮る（建物の奥行き・裏の面・浮いた物・継ぎ目の確認）。イベントは走らせない
## --audit_views=<JSON のパス>（既定は tools/audit_views.json。中段の広場・遺構 r02・r03）：[{"name", "room", "spawn", "at", "look", "pitch"}（プレイヤーのカメラ）
##   か {"name", "room", "spawn", "eye", "target"}（自由なカメラ。高い所・裏側から見る）, …]
## "wait"：構えてから撮るまでの刻み（既定 20。宙に置いて落ちる途中を撮るときは長く）。--audit_only=<名前,…> で一部だけ。--audit_state=night で停止の夜
## （停電の夜）、--audit_state=lit で電気のある夜（再始動のあとの夜。町の電気は戻って見せたあと）。向きごとの "state" で、その向きだけ替える
## （替わったら部屋を作り直す。画面が 0.6 秒暗くなるので、その向きは "wait": 60 ほどにする）
## "walk": true：撮るまでの間、look の向きへ歩き続ける（箱・樽に歩いて当たって止まるかの確かめ。自由なカメラでも "look" で向きを決める）
## "jump": n：撮るまでの間の初めの n 刻み、跳ぶボタンを押す（"walk" と合わせて、跳んで乗れない所・頭が当たる所の確かめ）
## "flags": [名前, …]：その向きの間だけ立てるフラグ（仕掛け・触れる物の状態：switch.<id>・door.<id>・broken.<id>・chest.<id>・beacon.<id>・ch1.drive_powered など）。
##   次の向きで下ろす。"unflags"：下ろすフラグ（拾った印 "got.<id>" など）。どちらも、変わったら部屋を作り直す
## "break": [id, …]：壊れた姿にする壊せる物（ボス部屋の柱はセーブしないのでフラグで作れない）
## "drop": [名前, …]：部屋に入った直後に下ろすフラグ（ボスのいない部屋で、閉じたままの炉心の扉を撮る：倒したことにして入り、すぐ取り消す）
## "then"・"then_wait"：待ったあとに立てるフラグと、それから撮るまでの刻み（扉が開く途中・球が入る途中。tools/audit_views_gimmicks.json）
## "pickups": [[種類, x, y, z], …]：敵が落とす物を置いて撮る（小物の見た目の確かめ。tools/audit_views_props3.json）
## "back_lights": [明るさ, ちらつき, 消えた割合]：部屋のオルドの背の上の遠くの町の灯（OrdoView.set_back_lights。既定は消えている）
func _audit_steps() -> Array:
	var path := String(main.args.get("audit_views", ProjectSettings.globalize_path("res://") + "../tools/audit_views.json"))
	var views: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	if main.args.has("audit_only"):
		var want: PackedStringArray = String(main.args["audit_only"]).split(",")
		views = views.filter(func(v): return v.name in want)
	var night := ["ch1.night", "ch1.ordo_stopped", "ch1.scolded", "ch1.debt_scene", "ch1.nico_rescued", "ch1.plaza_done"]
	var state := String(main.args.get("audit_state", "day"))
	var steps := []
	var cur := {"state": state, "flags": [], "broke": false}
	for v in views:
		steps.append({"ticks": 2, "setup": func():
			var g: GameSim = main.game
			g.god_mode = true
			var vs := String(v.get("state", state))
			var vn: bool = vs == "night" or vs == "lit"
			for f in night:
				g.set_flag(f, vn)
			g.set_flag("ch1.ordo_restarted", vs == "lit")
			if vs == "lit" and main.get("power") != null:
				main.power.pending.clear()
			var vf: Array = v.get("flags", [])
			var vu: Array = v.get("unflags", [])
			for f in cur.flags:
				g.set_flag(f, false)
			for f in vf:
				g.set_flag(f)
			var again: bool = vf != cur.flags or cur.broke or vu.any(func(f): return g.flag(f))
			for f in vu:
				g.set_flag(f, false)
			if g.room_id != v.room or vs != cur.state or again:
				g.load_room(v.room, v.get("spawn", ""))
			cur.state = vs
			cur.flags = vf
			cur.broke = v.has("break")
			for f in v.get("drop", []):
				g.set_flag(f, false)
			for id in v.get("break", []):
				for b in g.breakables:
					if b.id == id:
						g.break_breakable(b)
			g.pickups.clear()
			for k in v.get("pickups", []):
				g.spawn_pickup(k[0], 1, Vector3(k[1], k[2], k[3]))
				g.pickups[-1].vel = Vector3.ZERO
			for t in g.triggers:
				t.fired = true
			if v.has("eye"):
				var tg := RoomGeo.v3(v.target)
				_stand(RoomGeo.v3(v.get("at", [tg.x, tg.y, tg.z])), RoomGeo.v3(v.look) if v.has("look") else tg + Vector3(0, 0, 1))
			else:
				_stand(RoomGeo.v3(v.at), RoomGeo.v3(v.look))
				g.cam.pitch = float(v.get("pitch", 12.0)) * U.DEG
			main.snap_views()})
		var walk: bool = v.get("walk", false)
		var jump := int(v.get("jump", 0))
		steps.append({"ticks": int(v.get("wait", 20)), "input_fn": func(i): return {"move_y": 1.0 if walk else 0.0, "jump": i < jump}})
		# "then"：待ったあとに立てるフラグ（door.<id> は扉を開ける）、"then_wait"：それから撮るまでの刻み（扉が開く途中・球が入る途中など）
		if v.has("then"):
			steps.append({"ticks": int(v.get("then_wait", 10)), "setup": func():
				for f in v["then"]:
					if String(f).begins_with("door."):
						main.game.open_door(String(f).trim_prefix("door."))
					else:
						main.game.set_flag(f)
				cur.flags = cur.flags + v["then"]})
		var shot := {"ticks": 1, "shot": "audit_" + String(v.name), "input": {}, "check": func():
			var missing: Array = main.level.get_meta("missing_parts", [])
			return _check(missing.is_empty(), "%s の飾りの部品がそろっている（%s）" % [v.room, missing]),
			# 描画の数は撮った絵の数（撮影の間だけ描くので、撮る前に読むと 1 つ前の絵の数になる）
			"after": func(): print("描画 audit_%s：draw %d・物 %d・三角形 %d" % [v.name,
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])}
		# 遠景の窓（back_lights）は撮る直前に入れる（部屋を替えた直後は、次の刻みに部屋を作る TownPower.room_built が町の電気の値で上書きする）
		var bl: Array = v.get("back_lights", [])
		if v.has("eye") or bl.size() == 3:
			shot["cam"] = func():
				if bl.size() == 3 and main._ordo() != null:
					main._ordo().set_back_lights(float(bl[0]), float(bl[1]), float(bl[2]))
				if v.has("eye"):
					main.camera.global_position = RoomGeo.v3(v.eye)
					main.camera.look_at(RoomGeo.v3(v.target), Vector3.UP)
					main.camera.reset_physics_interpolation()
		steps.append(shot)
	return steps


## 遺構の全部屋を 1 枚ずつ撮る（--ruins_shots。部屋の形と色の確認用。イベントは走らせない）
func _ruins_survey_steps() -> Array:
	var list := [
		["r02", "from_r01", Vector3(0, 0, -10), Vector3(0, 0, 5)], ["r03", "from_r02", Vector3(0, 0, -16), Vector3(0, 0, 10)],
		["r04", "from_r03", Vector3(0, 0, -9.5), Vector3(0, 0, 6)], ["r05", "from_r04", Vector3(0, 0, -9.5), Vector3(0, 0, 8)],
		["r06", "fall", Vector3(0, 0, -12), Vector3(0, 0, 8)], ["r07", "from_r06", Vector3(0, 0, -16), Vector3(0, 0, 18)],
		["r08", "from_r07", Vector3(0, 0, -8.5), Vector3(0, 0, 0)], ["r09", "from_r08", Vector3(0, 0, -9.5), Vector3(0, 0, 8)],
		["r10", "from_r09", Vector3(0, 0, -9.5), Vector3(0, 0, 8)], ["r11", "from_r10", Vector3(-3, 21, -3.5), Vector3(3, 14, 3)],
		["r12", "from_r11", Vector3(0, 0, -16), Vector3(0, 0, 12)], ["r13", "from_r12", Vector3(0, 0, -12.5), Vector3(0, 0, 8)],
		["r14", "from_r12", Vector3(3, 0, 0), Vector3(-5, 0, 0)], ["r15", "from_r13", Vector3(0, 0, -9.5), Vector3(0, 0, 8)],
		["r16", "from_r15", Vector3(0, 20, -3), Vector3(0, 10, 3)], ["r17", "from_r12", Vector3(3, 0, 0), Vector3(-5, 0, 0)],
		["r18", "from_r16", Vector3(0, 0, -10), Vector3(0, 0, 6)], ["r19", "from_r18", Vector3(0, 0, 14.9), Vector3(0, 0, 0)],
		["r20", "from_r19", Vector3(0, 0, -8), Vector3(0, 0, 2)],
	]
	var steps := []
	for it in list:
		steps.append({"ticks": 2, "setup": func():
			var g: GameSim = main.game
			g.god_mode = true
			g.load_room("ch1." + it[0], it[1])
			for t in g.triggers:
				t.fired = true
			_stand(it[2], it[3])})
		steps.append({"ticks": 50, "input": {}})
		steps.append({"ticks": 1, "shot": "ruin_" + it[0], "input": {}})
	return steps


## 第 1 章 後半の画面の確認（--ch1b_shots）：B1 崩落・B2 配管広間・B3 ピストン・浮遊型・ボス・ノードの記憶・朝の町・章末
func _ch1b_steps() -> Array:
	var go := func(room: String, spawn: String, at: Vector3, look: Vector3, flags: Array = []):
		var g: GameSim = main.game
		g.god_mode = true
		# 前の場面のイベント・会話を片付ける
		g.story._event_queue.clear()
		g.story.dialogue = {}
		g.story._wait_time = 0.0
		g.story._has_wait_cond = false
		g.story._waiting_dialogue = false
		g.player_locked = false
		g.cam_focus = null
		for f in flags:
			if String(f).begins_with("-"):
				g.set_flag(String(f).substr(1), false)
			else:
				g.set_flag(f)
		# 歓声（ch1.cheer）を通らずに町へ戻る確かめ：町の電気の「戻ったのをまだ見せていない」を忘れる（朝の町を停電の姿で作らない）
		if main.get("power") != null:
			main.power.pending.clear()
		g.load_room(room, spawn)
		for t in g.triggers:
			t.fired = true
		_stand(at, look)
	var skip := func(n: int):
		for i in n:
			if main.game.story.blocking():
				main.game.story.confirm()
	var late := ["ch1.got_spark", "ch1.ordo_stopped", "ch1.night"]
	var all := [
		{"ticks": 230, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 60, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 2, "setup": func():
			go.call("ch1.r05", "from_r04", Vector3(0, 0, 0), Vector3(0, 0, 8), late)
			main.game.story.start_event("ch1.collapse")},
		{"ticks": 24, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(2)},
		{"ticks": 75, "input": {}},
		{"ticks": 1, "shot": "ch1b_01_collapse", "input": {}},
		{"ticks": 2, "setup": func(): skip.call(4)},
		{"ticks": 2, "setup": func(): go.call("ch1.r09", "from_r08", Vector3(0, 0, -9.5), Vector3(0, 0, 8), late + ["ch1.frame_fitted"])},
		{"ticks": 150, "input": {"move_y": 0.0}},
		{"ticks": 1, "shot": "ch1b_02_b2_pipes", "input": {}},
		{"ticks": 2, "setup": func(): go.call("ch1.r12", "from_r11", Vector3(0, 0, -10.5), Vector3(0, 0, 12), late + ["ch1.frame_fitted", "ch1.drive_powered", "switch.ch1.r12.s1", "switch.ch1.r12.s2"])},
		{"ticks": 130, "input": {}},
		{"ticks": 1, "shot": "ch1b_03_b3_pistons", "input": {}},
		{"ticks": 2, "setup": func(): go.call("ch1.r13", "from_r12", Vector3(0, 0, -9), Vector3(0, 3, 8), late + ["ch1.frame_fitted", "ch1.drive_powered"])},
		{"ticks": 150, "input": {}},
		{"ticks": 1, "shot": "ch1b_04_floaters", "input": {}},
		{"ticks": 2, "setup": func(): go.call("ch1.r19", "from_r18", Vector3(0, 0, 6), Vector3(0, 0, -8), late + ["ch1.frame_fitted", "ch1.boss_intro", "ch1.diagnosis"])},
		{"ticks": 420, "input": {}},
		{"ticks": 1, "shot": "ch1b_05_boss", "input": {}},
		{"ticks": 2, "setup": func():
			go.call("ch1.r20", "from_r19", Vector3(0, 0, -6), Vector3(0, 0, 2), late + ["ch1.frame_fitted", "ch1.boss_defeated", "ch1.ordo_restarted"])
			main.game.story.start_dialogue("ch1.node")},
		{"ticks": 2, "setup": func(): skip.call(4)},
		{"ticks": 70, "input": {}},
		{"ticks": 1, "shot": "ch1b_06_node_memory", "input": {}},
		{"ticks": 2, "setup": func(): skip.call(40)},
		{"ticks": 2, "setup": func(): go.call("ch1.mid", "start", Vector3(-4, 0, -4), Vector3(8, 0, 10), ["-ch1.night", "ch1.got_spark", "ch1.ordo_stopped", "ch1.ordo_restarted", "ch1.morning", "ch1.descent_permit", "ch1.plaza_done"])},
		{"ticks": 60, "input": {}},
		{"ticks": 1, "shot": "ch1b_07_morning_town", "input": {}},
		{"ticks": 2, "setup": func():
			go.call("ch1.upper", "start", Vector3(0, 0, 16), Vector3(0, 0, 40), ["-ch1.night", "ch1.got_spark", "ch1.ordo_restarted", "ch1.morning", "ch1.descent_permit", "ch1.drill_developed"])
			main.game.story.start_event("ch1.ending")},
		{"ticks": 240, "input": {}},
		{"ticks": 1, "shot": "ch1b_08_ending", "check": func(): return _check(main.game.story.running_event() or main.game.flag("ch1.complete"), "章末の演出が走る")},
		{"ticks": 2, "setup": func(): skip.call(40)},
		{"ticks": 90, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(40)},
		{"ticks": 60, "input": {}},
		{"ticks": 1, "check": func(): return _check(main.game.flag("ch1.complete"), "章末のフラグが立つ")},
	]
	# --only8：章末の場面だけ（撮り直し用）
	if main.args.has("only8"):
		return [{"ticks": 20, "input": {}}] + all.slice(all.size() - 8)
	return all


func _alive_count(kind: String) -> int:
	var n := 0
	for e in main.game.enemies:
		if e.kind == kind and e.alive:
			n += 1
	return n


func _arena_steps() -> Array:
	var steps := []
	# 子番機：跳びついてくる。銃で倒す
	steps.append_array([
		{"ticks": 2, "setup": func():
			_arena_start("mini")
			_stand(Vector3(0, 0, 2), Vector3(0, 0, -9))},
		{"ticks": 150, "input": {}},
		{"ticks": 1, "shot": "10_mini", "input": {}},
		{"ticks": 420, "input_fn": func(i): return {"lock_on": true, "fire": i % 8 < 4}},
		{"ticks": 1, "check": func():
			return _check(_alive_count("mini") < 3, "子番機を銃で倒せる")},
	])
	# 盾型：正面は装甲。光刃で盾を崩す
	steps.append_array([
		{"ticks": 2, "setup": func():
			_arena_start("shield")
			_stand(Vector3(0, 0, 3), Vector3(0, 0, -9))},
		{"ticks": 150, "input": {}},
		{"ticks": 1, "shot": "11_shield", "input": {}},
		{"ticks": 2, "setup": func():
			var s = main.game.enemies[1]
			for e in main.game.enemies:
				if e != s:
					e.alive = false
					main.game.phys.remove(e.body)
			s.become_alert()
			_stand(s.pos + Vector3(0, 0, 1.6), s.pos)},
		{"ticks": 360, "input_fn": func(i):
			for e in main.game.enemies:
				if e.state == "stunned":
					_seen["shield_broken"] = true
			return {"sword": i % 10 < 2}},
		{"ticks": 1, "shot": "11b_shield_blade", "check": func(): return _check(_seen.has("shield_broken"), "光刃で盾型の盾を崩せる")},
	])
	# 浮遊型：旋回して撃つ。銃で撃ち落とす
	steps.append_array([
		{"ticks": 2, "setup": func():
			_arena_start("floater")
			_stand(Vector3(0, 0, 2), Vector3(0, 0, -9))},
		{"ticks": 200, "input": {}},
		{"ticks": 1, "shot": "12_floater", "input": {}},
		{"ticks": 480, "input_fn": func(i): return {"lock_on": true, "fire": i % 8 < 4}},
		{"ticks": 1, "check": func(): return _check(_alive_count("floater") < 3, "浮遊型を銃で撃ち落とせる")},
	])
	# ボス「閂」：始まり → 回転薙ぎの予兆 → 核の露出 → 叩きつけ → 過熱 → 段階の移り変わり → 撃破
	steps.append_array([
		{"ticks": 2, "setup": func(): _arena_start("kannuki")},
		{"ticks": 150, "input": {}},
		{"ticks": 1, "shot": "13_kannuki_start", "input": {}, "check": func():
			return _check(main.game.boss != null and main.game.boss.state != "idle" and not main.game.boss_status().is_empty(), "閂の戦いが始まり、体力バーが出る")},
		{"ticks": 2, "setup": func():
			main.game.boss.debug_set_phase(1)
			main.game.boss.set_state("spin_windup")},
		{"ticks": 60, "input": {}},
		{"ticks": 1, "shot": "14_kannuki_spin", "input": {}},
		{"ticks": 2, "setup": func():
			var b = main.game.boss
			b.set_state("stuck")
			b.core_open = true},
		{"ticks": 40, "input": {}},
		{"ticks": 1, "shot": "15_kannuki_core", "input": {}},
		{"ticks": 2, "setup": func():
			var b = main.game.boss
			b.debug_set_phase(2)
			b.pos = Vector3(0, 0, 0)
			main.game.phys.set_feet(b.body, Vector3.ZERO)
			b.set_state("slam_windup")},
		{"ticks": 66, "input": {}},
		{"ticks": 1, "shot": "16_kannuki_slam", "input": {}},
		{"ticks": 2, "setup": func():
			var b = main.game.boss
			b.debug_set_phase(3)
			b.set_state("engage")
			b.heat_state = 2
			b.heat_time = 0.0},
		{"ticks": 90, "input": {}},
		{"ticks": 1, "shot": "17_kannuki_overheat", "input": {}},
		# 段階の移り変わり：大きく当てても境で止まり、次の区切りで段階が移る
		{"ticks": 2, "setup": func():
			var b = main.game.boss
			b.debug_set_phase(1)
			b.core_open = true
			main.game.damage_enemy(b, 700.0, main.game.player.pos, {"melee": true, "at": b.axis_center()})
			_check(b.hp >= 1200.0 * 0.66 - 0.5, "ボスの HP は 66% の境で止まる（段階を飛ばさない）")},
		{"ticks": 720, "input": {}},
		{"ticks": 1, "check": func(): return _check(main.game.boss.phase >= 2, "66% を割ると第 2 段階に移る")},
		{"ticks": 2, "setup": func():
			var b = main.game.boss
			b.debug_set_phase(3)
			b.core_open = true
			for i in 60:
				main.game.damage_enemy(b, 50.0, main.game.player.pos, {"melee": true, "at": b.axis_center()})},
		{"ticks": 30, "input": {}},
		{"ticks": 1, "check": func(): return _check(not main.game.boss.alive and main.game.story.flags.get("ch1.boss_defeated", false), "核を狙えば閂を倒せる（ch1.boss_defeated）")},
		{"ticks": 60, "input": {}},
		{"ticks": 1, "shot": "18_kannuki_defeated", "input": {}},
	])
	return steps


## 段階 D（音と UI）の画面の確認：ポーズ（地図）・持ち物・店・工房・顔のアイコンつきの会話・ボス戦の字幕
func _cp2d_steps() -> Array:
	var prep := func(room: String):
		main.arena_kind = ""
		main.args["room"] = room
		main.start_game(null)
		var g: GameSim = main.game
		g.god_mode = true
		for f in ["ch1.chores_started", "ch1.nico_rescued", "ch1.scolded", "ch1.debt_scene", "ch1.got_spark",
				"visited.ch1.training", "visited.ch1.lower", "visited.ch1.mid", "visited.ch1.upper", "visited.ch1.r01", "visited.ch1.r02", "visited.ch1.r03"]:
			g.set_flag(f)
		g.give_cells(340)
		g.give_item("weapon.spark")
		g.give_item("chip.charge")
		g.give_item("frame.vestige")
		g.add_material("scrap", 1)
		g.relics["relic.old_gear"] = true
		g.relics["relic.broken_lens"] = true
		g.guild_points = 20
		g.objective = "遺構の奥へ進み、動力の中継器を探す"
		g.drain_events()
	var steps := [
		{"ticks": 2, "setup": func(): prep.call("ch1.mid")},
		{"ticks": 30, "input": {}},
		{"ticks": 1, "check": func(): return _check(main.audio.current_music == "bgm_town_day", "昼の町では昼の町の曲が鳴る（%s）" % main.audio.current_music)},
		{"ticks": 1, "shot": "01_pause_map", "setup": func():
			main.pause()
			main.menu.show_pause(main, 3),
			"check": func(): return _check(main.menu.is_open() and main.state == "paused", "ポーズ画面が開く"),
			"after": func(): main.resume()},
		{"ticks": 1, "shot": "02_inventory", "setup": func():
			main.pause()
			main.menu.show_pause(main, 2),
			"after": func(): main.resume()},
		{"ticks": 1, "shot": "03_shop", "setup": func(): main.open_economy_ui("shop", "zakka"),
			"after": func(): main.resume()},
		{"ticks": 1, "shot": "04_workshop", "setup": func(): main.open_economy_ui("workshop", "yana", 1),
			"after": func(): main.resume()},
		{"ticks": 1, "check": func(): return _check(not main.menu.is_open() and main.state == "playing", "画面を閉じるとゲームに戻る")},
		{"ticks": 2, "setup": func(): main.game.story.start_dialogue("ch1.debt")},
		{"ticks": 100, "input": {}},
		{"ticks": 1, "shot": "05_dialogue", "input": {}, "check": func():
			return _check(main.hud._dlg_icon.visible and main.hud._dlg_icon.texture != null, "ヤーナの会話に顔のアイコンが出る")},
	]
	# 会話の顔（tools/face_icons.py の絵）：話し手ごと。ハルはフレームと適合する前（板と肩ひもなし）と後
	for c in [
			["ch1.yana.debt_a", "05b_face_haru", "haru_nf_laugh", []],
			["ch1.scold", "05c_face_burton", "burton_normal", []],
			["ch1.nico.training", "05d_face_nico", "nico_smile", []],
			["ch1.trude.plaza_after", "05e_face_trude", "trude_smile", []],
			["ch1.junker.day", "05f_face_junker", "junker_smile", []],
			["ch1.r12.thrusters", "05g_face_nagomi", "nagomi_happy", ["ch1.frame_fitted"]],
			["ch1.nico.found", "05h_face_haru_frame", "haru_smile", ["ch1.frame_fitted"]]]:
		steps.append_array([
			{"ticks": 2, "setup": func():
				for f in c[3]:
					main.game.set_flag(f)
				main.game.story.start_dialogue(c[0])},
			{"ticks": 100, "input": {}},
			{"ticks": 1, "shot": c[1], "input": {}, "check": func():
				var t: Texture2D = main.hud._dlg_icon.texture
				return _check(main.hud._dlg_icon.visible and t != null and t.resource_path.get_file() == c[2] + ".png",
					"%s の顔が %s（%s）" % [c[0], c[2], t.resource_path.get_file() if t else "なし"])},
		])
	steps.append_array([
		{"ticks": 2, "setup": func():
			prep.call("ch1.r19")
			pass},
		{"ticks": 400, "input_fn": func(i): return {"jump": i % 20 < 2 and not main.game.story.dialogue.is_empty()}},
		{"ticks": 2, "setup": func():
			main.game.player.teleport(Vector3(0, 0, 6), PI)
			main.game.cam.yaw = PI
			main.snap_views()},
		{"ticks": 240, "input": {}},
		{"ticks": 2, "setup": func():
			main._lines.clear()
			main._line_time = 0.0
			main.game.emit_event({"type": "bossLine", "who": "閂", "text": "……侵入者……回収屋の印を確認……排除する……"})},
		{"ticks": 40, "input": {}},
		{"ticks": 1, "shot": "06_boss_subtitle", "input": {}, "check": func():
			return _check(main.hud.subtitle_text().contains("排除") and main.audio.current_music == "bgm_boss", "ボス戦の字幕と、ボスの曲（%s）" % main.audio.current_music)},
	])
	return steps


## UI の部品（Codex の W2-08）の画面の確認（--ui_shots。見本の通しでも走る）：町の HUD・ボス戦の HUD（ロックオン・解析・弱点・
## チャージ・危険の HP・字幕）・会話（顔と選択肢）・ノードの記憶・ポーズ・状態・持ち物・店・工房・ギルド・セーブ・操作の設定・やられた画面
func _ui_steps() -> Array:
	var prep := func(room: String):
		main.arena_kind = ""
		main.args["room"] = room
		main.start_game(null)
		var g: GameSim = main.game
		g.god_mode = true
		for f in ["ch1.chores_started", "ch1.nico_rescued", "ch1.scolded", "ch1.debt_scene", "ch1.got_spark",
				"visited.ch1.training", "visited.ch1.lower", "visited.ch1.mid", "visited.ch1.upper"]:
			g.set_flag(f)
		g.give_cells(1240)
		g.give_item("weapon.spark")
		g.give_item("special.drill")
		g.add_material("scrap", 2)
		g.relics["relic.old_gear"] = true
		g.guild_points = 20
		g.objective = "遺構の奥へ進み、動力の中継器を探す"
		g.drain_events()
	return [
		# 町の HUD：HP・特殊武器・補修パック・主武器・セル・目的・調べるの案内・拾った知らせ
		{"ticks": 2, "setup": func():
			prep.call("sample.hub")
			_stand(Vector3(-6.4, 0, 8), Vector3(-8, 0, 8))},
		{"ticks": 30, "input": {}},
		{"ticks": 1, "setup": func(): main.hud.show_toast("錆鉄 ×1 を手に入れた")},
		{"ticks": 10, "input": {}},
		{"ticks": 1, "shot": "ui_01_hud", "input": {}, "check": func():
			return _check(main.hud._we_row.visible and main.hud._objective_box.visible and main.hud._prompt_box.visible, "HUD：特殊武器のゲージ・目的・調べるの案内が出る")},
		# HP が 3 割より上で減ったとき：通常の中身の後ろで、白磁色の減った分が遅れて縮む（r2）
		{"ticks": 2, "setup": func(): main.game.player.hp = main.game.player.max_hp * 0.62},
		{"ticks": 8, "input": {}},
		{"ticks": 1, "shot": "ui_01c_hp_damaged", "input": {}, "check": func():
			var h: Hud = main.hud
			h.sync(main.game, main.camera, 0.0)
			return _check(h._hp.lag > h._hp.value + 0.2 and h._hp.fill == UiArt.tex("ui_parts_gauge_hp_fill_full_r2"), "HP の減った分（白磁色）が遅れて縮む。3 割より上は通常の中身")},
		# 番機の警戒の合図（頭上の「！」の部品）
		{"ticks": 2, "setup": func():
			_arena_start("shield")
			_stand(Vector3(0, 0, 3), Vector3(0, 0, -9))},
		{"ticks": 20, "input": {}},
		{"ticks": 2, "setup": func():
			for e in main.game.enemies:
				e.set_state("idle")
				e.become_alert()},
		{"ticks": 1, "shot": "ui_01b_alert", "input": {}, "check": func():
			return _check(main.game.enemies.any(func(e): return e.alerting()), "番機が警戒すると頭上に「！」が出る")},
		# ボス戦：ロックオン（解析中）→ 解析済み・弱点があいている、チャージ 1 段目、危険の HP、字幕
		{"ticks": 2, "setup": func():
			_arena_start("kannuki")
			main.game.give_item("special.drill")
			main.game.give_item("weapon.spark")},
		{"ticks": 150, "input": {}},
		{"ticks": 40, "input": {"lock_on": true}},
		{"ticks": 1, "shot": "ui_02_boss_scan", "input": {"lock_on": true}, "check": func():
			return _check(main.hud._boss_box.visible and main.hud._reticle.visible and not main.hud._reticle.scanned, "ボスの体力の枠と、解析中の照準が出る")},
		{"ticks": 200, "input": {"lock_on": true}},
		{"ticks": 2, "setup": func():
			var g: GameSim = main.game
			g.give_item("chip.charge")
			if not g.charge_type():
				g.toggle_chip("chip.charge")
			var b = g.boss
			b.set_state("stuck")
			b.core_open = true
			g.player.hp = g.player.max_hp * 0.22
			main._lines.clear()
			main._line_time = 0.0
			g.emit_event({"type": "bossLine", "who": "閂", "text": "……侵入者……排除する……"}),
			"input": {"lock_on": true}},
		# チャージ（r2）：1 段目までは白磁の輪が一周する
		{"ticks": 25, "input": {"lock_on": true, "fire": true}},
		{"ticks": 1, "shot": "ui_03a_charge_filling", "input": {"lock_on": true, "fire": true}, "check": func():
			main.hud.sync(main.game, main.camera, 0.0)
			return _check(main.hud._charge.visible and main.hud._charge.stage == 0 and main.hud._charge.progress > 0.5, "チャージ：1 段目の輪が回っている")},
		{"ticks": 18, "input": {"lock_on": true, "fire": true}},
		{"ticks": 1, "shot": "ui_03_boss_weak", "input": {"lock_on": true, "fire": true}, "check": func():
			var h: Hud = main.hud
			# 危険の HP の点滅：明るいところで撮る（次の ui_03b は暗いところ）
			h._time = 0.0
			h.sync(main.game, main.camera, 0.0)
			return _check(h._reticle.scanned and h._reticle.weak and h._charge.visible and h._charge.stage == 1 and h._hp.lag > h._hp.value, "解析済みで弱点の照準・チャージ 1 段目・HP の減った分が出る")},
		{"ticks": 2, "setup": func():
			main.game.player.hurt_time = 0.0
			main.game.player.gun_charge = 1.3,
			"input": {"lock_on": true, "fire": true}},
		{"ticks": 1, "shot": "ui_03b_charge2", "input": {"lock_on": true, "fire": true}, "check": func():
			main.hud._time = PI * 1.5 / 9.0
			main.hud.sync(main.game, main.camera, 0.0)
			return _check(main.hud._charge.stage == 2, "チャージ 2 段目")},
		# 光刃の溜め斬り（r2）：白磁の輪が一周し、溜まりきると琥珀の輪
		{"ticks": 4, "input": {"lock_on": true}},
		{"ticks": 30, "input": {"lock_on": true, "sword": true}},
		{"ticks": 1, "shot": "ui_03c_blade_charge", "input": {"lock_on": true, "sword": true}, "check": func():
			main.hud.sync(main.game, main.camera, 0.0)
			return _check(main.hud._charge.visible and main.hud._charge.stage == 0 and main.hud._charge.progress > 0.5, "光刃の溜め：白磁の輪が回っている")},
		{"ticks": 14, "input": {"lock_on": true, "sword": true}},
		{"ticks": 1, "shot": "ui_03d_blade_ready", "input": {"lock_on": true, "sword": true}, "check": func():
			main.hud.sync(main.game, main.camera, 0.0)
			return _check(main.hud._charge.visible and main.hud._charge.stage == 2, "光刃の溜め：溜まりきると琥珀の輪")},
		{"ticks": 4, "input": {"lock_on": true}},
		# 会話：顔の枠・名前の札・選択肢
		{"ticks": 2, "setup": func():
			prep.call("ch1.mid")
			main.game.story.start_dialogue("ch1.debt")},
		{"ticks": 400, "input_fn": func(i):
			var d: Dictionary = main.game.story.dialogue
			return {"jump": i % 20 < 2 and not d.is_empty() and not d.has("choices")}},
		{"ticks": 60, "input": {}},
		{"ticks": 1, "shot": "ui_04_dialogue_choice", "input": {}, "check": func():
			var h: Hud = main.hud
			return _check(h._dlg.visible and h._dlg_choices.visible and h._dlg_icon.visible, "会話の枠に顔と選択肢が出る")},
		{"ticks": 2, "setup": func():
			main.game.story.dialogue = {}
			main.game.story.start_dialogue("ch1.node")},
		{"ticks": 160, "input_fn": func(i): return {"jump": i % 40 < 2 and i < 120}},
		{"ticks": 1, "shot": "ui_05_node_memory", "input": {}, "check": func():
			return _check(main.hud._mem_box.visible, "ノードの記憶の取り込みの枠が出る")},
		{"ticks": 2, "setup": func(): main.game.story.dialogue = {}},
		{"ticks": 2, "setup": func():
			prep.call("ch1.mid")
			main.game.give_item("chip.charge")},
		{"ticks": 20, "input": {}},
		_menu_shot("ui_06_pause", func(): main.menu.show_pause(main, 0), func():
			return _check(main.menu.buttons.size() == 11 and main.menu.buttons[1].icon != null, "ポーズの行に絵（回収屋の印など）が付く")),
		_menu_shot("ui_07_status", func(): main.menu.show_pause(main, 1)),
		_menu_shot("ui_08_items", func(): main.menu.show_pause(main, 2)),
		{"ticks": 1, "shot": "ui_09_shop", "setup": func(): main.open_economy_ui("shop", "zakka"), "after": func(): main.resume()},
		{"ticks": 1, "shot": "ui_10_workshop", "setup": func(): main.open_economy_ui("workshop", "yana", 0), "after": func(): main.resume()},
		{"ticks": 1, "shot": "ui_11_guild", "setup": func(): main.open_economy_ui("guild", "main"), "after": func(): main.resume()},
		_menu_shot("ui_12_save", func(): main.menu.show_save(main, true)),
		_menu_shot("ui_13_controls", func(): main.menu.show_controls(func(): main.resume())),
		{"ticks": 1, "shot": "ui_14_retry", "setup": func(): main._open_retry(), "after": func(): main.resume(), "check": func():
			return _check(main.menu.is_open() and main.menu.buttons.size() == 3, "やられた画面：3 つの選択肢")},
		{"ticks": 2, "input": {}},
	]


## ポーズから開くメニューの画面を撮る手順（撮ったあとゲームに戻る）
func _menu_shot(name: String, open: Callable, check := Callable()) -> Dictionary:
	var d := {"ticks": 1, "shot": name, "setup": func():
		main.pause()
		open.call(),
		"after": func(): main.resume()}
	if check.is_valid():
		d["check"] = check
	return d


## ゲームパッドの操作の設定画面（--pad_shots）：ポーズから開く・割り当て待ち・割り当て・入れ替え・初期に戻す
func _pad_steps() -> Array:
	var press := func(i: int):
		var e := InputEventJoypadButton.new()
		e.button_index = i
		e.pressed = true
		main.menu.feed_event(e)
	var open_controls := func():
		main.pause()
		main.menu.show_pause(main, 9)
		main.menu.buttons[9].pressed.emit()
	return [
		{"ticks": 2, "setup": func():
			PadConfig.path = "user://demo_input.cfg"
			PadConfig.reset_all()},
		{"ticks": 1, "shot": "01_controls", "setup": func():
			open_controls.call()
			press.call(7),
			"check": func(): return _check(main.menu.buttons.size() == PadConfig.ACTIONS.size() + 9 and main.menu.pad_info_text().contains("ボタン 7"), "操作の設定の画面が開き、押したボタンの番号が出る"),
			"after": func(): main.resume()},
		{"ticks": 1, "shot": "02_listening", "setup": func():
			open_controls.call()
			main.menu.buttons[0].pressed.emit(),
			"check": func(): return _check(main.menu._listen == "jump", "ジャンプの割り当て待ちになる"),
			"after": func(): main.resume()},
		{"ticks": 1, "shot": "03_assigned", "setup": func():
			open_controls.call()
			main.menu.buttons[0].pressed.emit()
			press.call(3),
			"check": func(): return _check(PadConfig.pad.jump == "b3" and PadConfig.pad.special == "b0", "Y を割り当てると、特殊武器と入れ替わる"),
			"after": func(): main.resume()},
		{"ticks": 1, "shot": "04_ps_preset", "setup": func():
			open_controls.call()
			main.menu.buttons[PadConfig.ACTIONS.size() + 6].pressed.emit(),
			"check": func(): return _check(PadConfig.pad.jump == "b1" and PadConfig.code_short("b1") == "×", "PS 配置にすると × がジャンプ・決定になる"),
			"after": func(): main.resume()},
		{"ticks": 2, "setup": func():
			PadConfig.reset_all()
			DirAccess.remove_absolute("user://demo_input.cfg")
			PadConfig.path = PadConfig.PATH
			PadConfig.load_file()
			PadConfig.apply()},
		{"ticks": 1, "check": func(): return _check(PadConfig.pad.jump == "b0" and main.state == "playing", "初期に戻して、ゲームに戻る")},
	]


func _check(cond: bool, what: String) -> bool:
	print(("✓ " if cond else "✗ ") + what)
	if not cond:
		failures.append(what)
	return cond


## 立ち位置と向きを決める（見る先の方を向く）
func _stand(at: Vector3, look: Vector3) -> void:
	var g: GameSim = main.game
	var yaw := U.dir_to_yaw(look.x - at.x, look.z - at.z)
	g.player.teleport(at, yaw)
	g.cam.yaw = yaw
	main.snap_views()


## 撮影を待っている間は true（ゲームを進めない）
func holding() -> bool:
	return _pending_shot != ""


## 1 刻み分の入力（main の _physics_process から呼ばれる）
func next_input() -> InputFrame:
	if _bot_active:
		return _bot_input()
	if _step >= _steps.size():
		return InputFrame.new()
	var s: Dictionary = _steps[_step]
	if _tick == 0:
		_cur = s
		if s.has("setup"):
			s.setup.call()
		if s.has("check"):
			s.check.call()
		if s.has("shot"):
			_pending_shot = s.shot
		if s.has("done"):
			_finish()
	var d: Dictionary = {}
	if s.has("input"):
		d = s.input
	elif s.has("input_fn"):
		d = s.input_fn.call(_tick)
	_tick += 1
	if _tick >= s.ticks:
		_tick = 0
		_step += 1
	return InputFrame.of(d)


## 通しの自動操作：前の刻みの入力が使われたら、操作役（Ch1Run）を 1 刻み進めて次の入力をもらう
func _bot_input() -> InputFrame:
	if _bot_consumed:
		_bot_consumed = false
		bot_ticks += 1
		if bot_shot_every > 0 and bot_ticks % bot_shot_every == 0 and _pending_shot == "":
			_pending_shot = "auto_%04d" % (bot_ticks / bot_shot_every)
		bot_ticked.emit()
	_bot_consumed = true
	var f := InputFrame.of(_bot_frame)
	_bot_frame = {}
	return f


## --- Ch1Run の運転役の窓口 ---
func tick(f: Dictionary) -> void:
	_bot_frame = f
	await bot_ticked


func shot(shot_name: String) -> void:
	_pending_shot = shot_name
	await bot_shot_done


func milestone(shot_name: String) -> void:
	# 節目までの刻み（通しの長さの内訳。前の版と比べる）
	print("節目 %s：%d 刻み" % [shot_name, bot_ticks])
	await shot(shot_name)


func after_warp() -> void:
	main.snap_views()


## 「はじめから」から「第 1 章 クリア」までを、実際のゲームの進行（画面・音・UI つき）の中で自動で遊ぶ
func _run_bot() -> void:
	var t0 := Time.get_ticks_msec()
	var g: GameSim = main.game
	g.god_mode = true
	_bot_active = true
	var run := Ch1Run.new(self, self)
	# --ch1_skip_scenes：オープニングと停止の場面を、長押しのスキップで飛ばして進める（見たときと結果は同じ。通しの刻みが短くなる）
	run.skip_scenes = main.args.has("ch1_skip_scenes")
	# --ch1_no_lever：近道のレバー（r17）を引かずに章を終える（隠し部屋 r14 へは再始動の後のエレベーター、B4 からの帰り道も通る）
	run.pull_lever = not main.args.has("ch1_no_lever")
	await run.play_all(g)
	_bot_active = false
	var secs := Time.get_ticks_msec() - t0
	var game_secs: float = g.play_time
	print("通し：ゲーム内 %d 分 %d 秒（%d 刻み）、実時間 %.1f 秒、撮影 %d 枚、フラグ ch1.complete=%s" % [
		int(game_secs / 60.0), int(game_secs) % 60, bot_ticks, secs / 1000.0, shots_taken, str(g.flag("ch1.complete"))])
	_check(g.flag("ch1.complete"), "自動操作が第 1 章をクリアまで遊びきる")
	if not run.pull_lever:
		_check(not g.flag("ch1.shortcut_open"), "レバーを引かない通し：近道のフラグは立たないまま")
	_finish()


## Ch1Run の確認用（TestHelpers と同じ形）
func expect(cond: bool, msg: String) -> void:
	_check(cond, msg)


func near(a: float, b: float, tol: float, msg: String) -> void:
	_check(absf(a - b) <= tol, "%s（%.3f、期待 %.3f±%.3f）" % [msg, a, b, tol])


func between(v: float, lo: float, hi: float, msg: String) -> void:
	_check(v > lo and v < hi, "%s（%.3f、期待 %.3f〜%.3f）" % [msg, v, lo, hi])


func _process(_dt: float) -> void:
	if not _started:
		_started = true
		main.show_title()
		for i in 10:
			await get_tree().process_frame
		await _shoot("00_title")
		if main.args.has("ch1_full"):
			main.start_game(null)
			for i in 30:
				await get_tree().physics_frame
			_run_bot()
			return
		if not (main.args.has("ch1_shots") or main.args.has("town_shots") or main.args.has("town_audit") or main.args.has("ruins_shots") or main.args.has("ch1b_shots") or main.args.has("pad_shots") or main.args.has("nico_shots") or main.args.has("trude_shots") or main.args.has("shopkeeper_shots")):
			main.args["mvp"] = "1"   # 見本の前半は古い試験場（mvp.main）で進める
		if main.args.has("junker_shots"):
			main.args.erase("mvp")
		if main.args.has("townsfolk_shots") or main.args.has("talk_cam_shots") or main.args.has("letterbox_shots"):
			main.args.erase("mvp")   # 町の住人・会話のカメラ・イベントの黒帯の確認は第 1 章で
		if main.args.has("blackout_shots"):
			main.args.erase("mvp")   # 停電の夜の確認は第 1 章の町で
		main.start_game(null)
		main.game.god_mode = true
		for i in 30:
			await get_tree().physics_frame
		_pending_shot = "01_start"
	# 通しの自動操作：店・工房・ギルドの画面が開いたら、撮ってから閉じる（プレイヤーなら選んで閉じる）
	if _bot_active and main.state == "paused" and main.menu.is_open() and _pending_shot == "" and not _shooting:
		_ui_shots += 1
		_cur = {"after": func(): main.resume()}
		_pending_shot = "ui_%02d" % _ui_shots
	if _pending_shot != "" and not _shooting:
		_shooting = true
		var name := _pending_shot
		if _cur.has("cam"):
			_cur.cam.call()
		await _shoot(name)
		if _cur.has("after"):
			_cur.after.call()
		_pending_shot = ""
		_shooting = false
		bot_shot_done.emit()


func _shoot(name: String) -> void:
	# 画面なし（CI の通しのテスト）では撮影しない
	if DisplayServer.get_name() == "headless":
		await get_tree().process_frame
		return
	RenderingServer.render_loop_enabled = true
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	RenderingServer.render_loop_enabled = false
	var path := "%s/%s.png" % [out_dir, name]
	if main.args.has("jpg"):
		# 小さな JPEG（docs/progress_shots 用）
		img.resize(960, 540, Image.INTERPOLATE_BILINEAR)
		path = "%s/%s.jpg" % [out_dir, name]
		img.save_jpg(path, 0.82)
	else:
		img.save_png(path)
	shots_taken += 1
	print("撮影：", path)


func _finish() -> void:
	RenderingServer.render_loop_enabled = true
	print("見本の完了（失敗 %d 件）" % failures.size())
	main.quit(1 if failures.size() > 0 else 0)


## イベントの黒帯とスキップの確認（--letterbox_shots。--letterbox=ordo,node,plaza,ending で一部だけ。--touch でスマホの画面の操作つき）：
## 場面ごとに、黒帯の会話が出たところで、スキップを半分（0.5 秒）押した画面（後）と、黒帯を切った今までの画面（前）を撮る。
## 章末（ending）は、スキップしたあと（遊びの表示が戻った画面）を撮る
func _letterbox_steps() -> Array:
	var line := ["ch1.opening_done", "ch1.chores_started", "ch1.t_move", "ch1.t_jump", "ch1.t_shoot", "ch1.t_dash", "ch1.nico_ran",
		"ch1.nico_rescued", "ch1.scolded", "ch1.debt_scene", "ch1.night", "ch1.ordo_stopped", "ch1.plaza_done", "ch1.got_spark",
		"ch1.fell_to_b2", "ch1.chase_seen", "ch1.r07.seal_open", "ch1.frame_fitted", "ch1.r08.trained", "ch1.blade_online",
		"ch1.first_beacon", "ch1.drive_powered", "ch1.shortcut_open", "ch1.diagnosis", "ch1.boss_intro", "ch1.boss_defeated",
		"ch1.ordo_restarted", "ch1.morning", "ch1.descent_permit", "ch1.drill_developed"]
	# [名前, 部屋, この本筋のフラグまで, 立つ所, 見る所, 始めるイベント, 撮る会話, そのときの目的]（フラグは足していくので、物語の順に並べる）
	var cases := [["ordo", "ch1.lower", "ch1.scolded", Vector3(68.8, 0, -10.5), Vector3(70.2, 0, -10.5), "ch1.ordo_legs", "ch1.ordo_legs.day",
			"ギルドのバートンのところへ報告に行く（町の上段）"],
		["plaza", "ch1.mid", "ch1.plaza_done", Vector3(0, 0, 1.0), Vector3(0, 0, 9), "ch1.plaza", "ch1.plaza", "広場へ（町の中段）。外が騒がしい"],
		["node", "ch1.r20", "ch1.ordo_restarted", Vector3(0.9, 0, -6.3), Vector3(0, 0, 0), "ch1.restart", "ch1.node", "奥の炉心の扉へ（オルドを再始動する）"],
		["ending", "ch1.upper", "ch1.descent_permit", Vector3(0, 0, 22.6), Vector3(0, 0, 24), "ch1.scope", "ch1.ending.a",
			"町の展望台（上段）へ。ひび割れた壁（駆動層）や、依頼板の依頼も片づけられる"]]
	if main.args.has("letterbox"):
		var want: PackedStringArray = String(main.args.letterbox).split(",")
		cases = cases.filter(func(c): return c[0] in want)
	var hold_touch := func(on: bool):
		var tc: TouchControls = main.touch
		if on:
			tc._touch_down(9, tc.skip_center())
		else:
			tc._touch_up(9, tc.skip_center())
	var steps := [
		{"ticks": 230, "input": {}},
		{"ticks": 2, "setup": func(): _talk_skip()},
		{"ticks": 60, "input": {}},
		{"ticks": 2, "setup": func(): _talk_skip()},
	]
	for cs in cases:
		var target: String = cs[6]
		steps.append_array([
			{"ticks": 2, "setup": func():
				var g: GameSim = main.game
				g.god_mode = true
				# 前の場面の台本の残りは走らせない
				g.story.stop_all()
				g.player_locked = false
				g.cam_focus = null
				g.cam_eye = null
				g.cam_focus_time = 0.0
				for f in line.slice(0, line.find(cs[2]) + (1 if cs[2] == "ch1.descent_permit" else 0)):
					g.set_flag(f)
				if g.flag("ch1.morning"):
					g.set_flag("ch1.night", false)
				if cs[0] == "ending":
					g.set_flag("ch1.drill_developed")
				g.load_room(cs[1], "")
				for t in g.triggers:
					t.fired = true
				g.objective = cs[7]
				main.hud.cinema_enabled = true
				_stand(cs[3], cs[4])},
			{"ticks": 30, "input": {}},
			{"ticks": 2, "input": {}, "setup": func(): main.game.story.start_event(cs[5])},
			# 撮る会話まで送り、出しきるまで待つ（会話の間は台本が止まるので、待つ刻みは多めでよい）
			{"ticks": 700, "input_fn": func(i):
				var d: Dictionary = main.game.story.dialogue
				return {} if d.is_empty() or String(d.id) == target else {"confirm": i % 6 < 3}},
			{"ticks": 1, "check": func():
				var d: Dictionary = main.game.story.dialogue
				return _check(String(d.get("id", "")) == target and int(d.shown) >= String(d.text).length() and main.game.cinematic(),
					"%s：黒帯の会話（%s）が出ている" % [cs[0], d.get("id", "")])},
		])
		if cs[0] == "ending":
			# 章末を最後までスキップ：遊びの表示が戻り、「第 1 章 クリア！」の知らせ
			steps.append_array([
				{"ticks": 61, "input": {"skip": true}},
				{"ticks": 20, "input": {}},
				{"ticks": 1, "shot": "lb_ending_skipped", "input": {}, "check": func():
					var g: GameSim = main.game
					return _check(g.flag("ch1.complete") and g.room_id == "ch1.upper" and not g.cinematic() and main.hud._play.visible,
						"章末をスキップ：クリアのフラグ、遊びの表示が戻る")},
			])
			continue
		steps.append_array([
			{"ticks": 30, "input": {"skip": true}, "setup": func():
				if main.touch.active:
					hold_touch.call(true)},
			{"ticks": 1, "shot": "lb_%s_after" % cs[0], "input": {"skip": true}, "check": func():
				return _check(absf(main.game.skip_hold - 0.5) < 0.05 and main.hud.cinema_amount() >= 1.0, "%s：黒帯が出て、スキップを半分押している（%.2f 秒）" % [cs[0], main.game.skip_hold])},
			{"ticks": 1, "shot": "lb_%s_before" % cs[0], "input": {"skip": true}, "setup": func():
				main.hud.cinema_enabled = false
				if main.touch.active:
					hold_touch.call(false)},
			{"ticks": 2, "input": {}, "setup": func(): main.hud.cinema_enabled = true},
		])
	return steps


## 会話のカメラ（view/talk_camera.gd）の確認（--talk_cam_shots。--talk_cam=shopkeeper,yana で一部だけ）：住人の正面に立って調べるボタンで話しかけ、
## 会話のカメラを切った画面（前：ふだんのカメラのまま）と入れた画面（後）を撮る。会話を送り終えると、話しかける前のカメラ（yaw・pitch）へ戻る
func _talk_cam_steps() -> Array:
	# [名前, 部屋, 住人の id, ハルの立つ所]（立つ所は、住人に話せる距離 2.2m 以内の正面）
	var cases := [["shopkeeper", "ch1.mid", "npc_shopkeeper", Vector3(24, 0, 3.0)], ["junker", "ch1.mid", "npc_junker", Vector3(38, 0, 3.0)],
		["yana", "ch1.workshop", "npc_yana", Vector3(2.45, 0, 2.0)], ["burton", "ch1.guild", "npc_burton", Vector3(0, 0, 3.4)],
		["trude", "ch1.mayor", "npc_trude", Vector3(0, 0, 1.4)], ["gen", "ch1.lower", "npc_gen", Vector3(-6.4, 0, -8)],
		["martha", "ch1.lower", "npc_martha", Vector3(30, 0, 1.4)], ["nico", "ch1.training", "npc_nico", Vector3(6, 0, 36.2)]]
	if main.args.has("talk_cam"):
		var want: PackedStringArray = String(main.args.talk_cam).split(",")
		cases = cases.filter(func(c): return c[0] in want)
	var cam0 := {}
	var steps := [
		{"ticks": 230, "input": {}},
		{"ticks": 2, "setup": func(): _talk_skip()},
		{"ticks": 60, "input": {}},
		{"ticks": 2, "setup": func(): _talk_skip()},
	]
	for cs in cases:
		steps.append_array([
			{"ticks": 2, "setup": func():
				var g: GameSim = main.game
				g.god_mode = true
				for f in ["ch1.opening_done", "ch1.chores_started", "ch1.t_move"]:
					g.set_flag(f)
				if g.room_id != cs[1]:
					g.load_room(cs[1], "")
				for t in g.triggers:
					t.fired = true
				main.camera.talk_enabled = false
				var npc: Array = g.npcs.filter(func(n): return n.id == cs[2])
				_stand(cs[3], npc[0].pos if not npc.is_empty() else cs[3] + Vector3(0, 0, 2))},
			{"ticks": 40, "input": {}},
			{"ticks": 2, "input": {"jump": true}, "setup": func():
				cam0["yaw"] = main.game.cam.yaw
				cam0["pitch"] = main.game.cam.pitch},
			{"ticks": 90, "input": {}},
			{"ticks": 1, "shot": "talk_%s_before" % cs[0], "input": {}, "check": func():
				return _check(not main.game.story.dialogue.is_empty() and main.game.talk_npc == cs[2], "%s に話しかけると会話が始まる（%s）" % [cs[2], main.game.talk_npc])},
			{"ticks": 60, "input": {}, "setup": func(): main.camera.talk_enabled = true},
			{"ticks": 1, "shot": "talk_%s_after" % cs[0], "input": {}, "check": func():
				var f: Dictionary = main.camera.talk_frame()
				print("会話のカメラ %s：%s" % [cs[0], f])
				return _check(main.camera.talk_weight() >= 1.0 and not f.is_empty(), "%s：会話のカメラが話し相手へ寄る" % cs[0])},
		])
		# --talk_cam_zoom：会話のカメラと同じ場所から、視野を狭めて話し相手の頭と首だけを撮る（近くの粗の確認用。画素を増やした会話のカメラと同じ見え方）
		if main.args.has("talk_cam_zoom"):
			steps.append({"ticks": 1, "shot": "talk_%s_zoom" % cs[0], "input": {}, "cam": func(): _talk_zoom(cs[2], true),
				"after": func(): _talk_zoom(cs[2], false)})
		steps.append_array([
			{"ticks": 2, "setup": func():
				_talk_skip()
				# 店の画面が開いたら閉じる（開いている間はゲームが進まない）
				get_tree().create_timer(0.4).timeout.connect(func():
					if main.state == "paused" and main.menu.is_open():
						main.resume())},
			{"ticks": 45, "input": {}},
			{"ticks": 1, "check": func():
				var fwd: Vector3 = main.camera.forward_dir()
				var ok: bool = main.camera.talk_weight() == 0.0 and main.game.story.dialogue.is_empty() \
					and main.game.cam.yaw == cam0.yaw and main.game.cam.pitch == cam0.pitch \
					and absf(U.wrap_angle(atan2(fwd.x, fwd.z) - cam0.yaw)) < 0.02
				return _check(ok, "%s：会話のあとは話しかける前のカメラへ戻る" % cs[0])},
		])
	return steps


## --talk_cam_zoom の撮影：on で会話のカメラの場所に視野 13 度のカメラを置いて住人 id の顔（少し下）を見る（画面の飾りは隠す）。off で元へ
var _zoom_cam: Camera3D = null
func _talk_zoom(id: String, on: bool) -> void:
	var layers: Array = [main.hud, main.touch]
	if not on:
		if _zoom_cam != null:
			_zoom_cam.queue_free()
			_zoom_cam = null
		main.camera.make_current()
		if main.hud != null and is_instance_valid(main.hud):
			main.hud.visible = true
		if main.touch != null:
			main.touch.shot_hidden = false   # 見せるかは main の set_shown が決める
		return
	var npc: Array = main.game.npcs.filter(func(n): return n.id == id)
	if npc.is_empty():
		return
	var face: Vector3 = npc[0].pos + Vector3(0, TalkCamera.face_height(id) - 0.05, 0)
	_zoom_cam = Camera3D.new()
	main.camera.get_parent().add_child(_zoom_cam)
	_zoom_cam.global_position = main.camera.global_position
	_zoom_cam.look_at(face, Vector3.UP)
	_zoom_cam.fov = 13.0
	_zoom_cam.near = main.camera.near
	_zoom_cam.make_current()
	for l in layers:
		if l != null and is_instance_valid(l):
			l.visible = false
	if main.touch != null:
		main.touch.shot_hidden = true   # main が毎フレーム set_shown で戻すので（--touch のスマホの撮影）


## 会話を送り終える（会話の続きのイベントの会話も）
func _talk_skip() -> void:
	# 黒帯の場面（第 1 章のオープニングなど）も長押しのスキップと同じに飛ばす（会話のカメラは黒帯の場面では使わない。
	# 飛ばさないと、オープニングが続く間に部屋を移って、どの住人でも会話のカメラが寄らなかった）
	if main.game.skippable():
		main.game.story.begin_skip()
	for i in 40:
		if main.game.story.blocking():
			main.game.story.confirm()


## 部屋の見た目の確認（--stage_shots）：キットを付けた部屋を、プレイヤーのカメラでいくつかの向きから撮る。イベントは走らせない
## [名前, 部屋, 目印, 立つ所, 見る所, 見下ろす角度（度）]
func _stage_steps() -> Array:
	var views := [
		["r02_entry", "ch1.r02", "from_r01", Vector3(0, 0, -10), Vector3(0, 0, 5), 10.0],
		["r02_west", "ch1.r02", "from_r01", Vector3(6, 0, -9), Vector3(-9, 0, 3), 10.0],
		["r02_east", "ch1.r02", "from_r01", Vector3(-7, 0, 7), Vector3(10, 0, -1), 10.0],
		["r02_back", "ch1.r02", "from_r03", Vector3(0, 0, 10), Vector3(0, 0, -6), 12.0],
		["r03_entry", "ch1.r03", "from_r02", Vector3(0, 0, -16), Vector3(0, 0, 10), 8.0],
		["r03_mid", "ch1.r03", "from_r02", Vector3(0, 0, -2.5), Vector3(0, 0, 12), 14.0],
		["r03_back", "ch1.r03", "from_r04", Vector3(0, 0, 16.5), Vector3(0, 0, -10), 8.0],
		["r03_pit", "ch1.r03", "from_r02", Vector3(0.6, 0, -1.2), Vector3(0, 0, 12), 24.0],
	]
	if main.args.has("stage_view"):
		var want: PackedStringArray = String(main.args["stage_view"]).split(",")
		views = views.filter(func(v): return v[0] in want)
	var steps := []
	for v in views:
		steps.append({"ticks": 2, "setup": func():
			var g: GameSim = main.game
			g.god_mode = true
			# --stage_plain：キットと飾りを外して（灰色の箱のまま）撮る。描画の数の比較用
			if main.args.has("stage_plain"):
				var r: Dictionary = g.world.room(v[1])
				r.erase("kit")
				r.erase("dress")
				for s in r.geometry:
					s.erase("skin")
					s.erase("hide")
			g.load_room(v[1], v[2])
			for t in g.triggers:
				t.fired = true
			_stand(v[3], v[4])
			g.cam.pitch = float(v[5]) * U.DEG
			main.snap_views()})
		steps.append({"ticks": 40, "input": {}})
		steps.append({"ticks": 1, "shot": "stage_" + v[0], "input": {}, "check": func():
			print("描画 %s：環境光 %.2f・draw %d・物 %d・三角形 %d" % [v[0], (main.sun.get_meta("env") as Environment).ambient_light_energy,
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
			var missing: Array = main.level.get_meta("missing_parts", [])
			return _check(missing.is_empty(), "部屋 %s の飾りの部品がそろっている（%s）" % [v[1], missing])})
	return steps


## ジャンク屋（junker.glb）の確認（--junker_shots）：中段のジャンク屋の前に立つ（待機）・話す（smirk → 笑顔の区画 1）・会話のあと
func _junker_steps() -> Array:
	var skip := func(n: int):
		for i in n:
			if main.game.story.blocking():
				main.game.story.confirm()
	var info := func() -> Dictionary: return main.props_view._npc_models.get("npc_junker", {})
	var clip := func() -> String: return String(info.call().get("clip", ""))
	var expr := func() -> int: return int(info.call().get("expr", -1))
	var go := func(at: Vector3, look: Vector3):
		var g: GameSim = main.game
		g.god_mode = true
		for f in ["ch1.opening_done", "ch1.chores_started", "ch1.t_move"]:
			g.set_flag(f)
		g.load_room("ch1.mid", "start")
		for t in g.triggers:
			t.fired = true
		_stand(at, look)
	return [
		{"ticks": 230, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		{"ticks": 60, "input": {}},
		{"ticks": 2, "setup": func(): skip.call(30)},
		# ハルをジャンク屋の正面から横へ（店主と同じ 1.3m では、ハルの頭でジャンク屋が隠れた）
		{"ticks": 2, "setup": func(): go.call(Vector3(40.4, 0, 2.5), Vector3(38.0, 0, 5))},
		{"ticks": 50, "input": {}},
		{"ticks": 1, "shot": "junker_01_stall", "input": {}, "check": func():
			return _check(not info.call().is_empty() and clip.call() == "idle", "ジャンク屋のモデルが立つ（%s）" % clip.call())},
		{"ticks": 2, "setup": func(): main.game.story.start_dialogue("ch1.junker.day")},
		{"ticks": 100, "input": {}},
		{"ticks": 1, "shot": "junker_02_talk", "input": {}, "check": func():
			return _check(expr.call() == 1, "ジャンク屋の笑み（smirk → 区画 1、%d）" % expr.call())},
		{"ticks": 2, "setup": func(): skip.call(10)},
		{"ticks": 30, "input": {}},
		{"ticks": 1, "shot": "junker_03_after", "input": {}, "check": func():
			return _check(expr.call() == 0, "会話のあとは通常の顔（区画 0、%d）" % expr.call())},
	]

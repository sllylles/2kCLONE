extends Node
## Sound effects, ambient loops and music. Sfx.play("name") picks a random variation (name0, name1, ...).

const DIR := "res://assets/audio/"
var streams := {}
var pool: Array = []
var loops := {}            # name -> AudioStreamPlayer (looping)
var music: AudioStreamPlayer
var music_idx := 0
var last_play := {}
var bird_t := 6.0
var bird_rate := 0.0       # 0 = no birds (frozen); grows as the world thaws

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 12:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		pool.append(p)
	music = AudioStreamPlayer.new()
	add_child(music)
	music.finished.connect(_next_music)
	Game.settings_changed.connect(_apply_volume)
	call_deferred("_start")

func _start() -> void:
	set_loop("wind", true, 0.5)
	_next_music()

func _stream(name: String) -> AudioStream:
	if streams.has(name):
		return streams[name]
	var path := DIR + name + ".wav"
	var s: AudioStream = null
	if ResourceLoader.exists(path):
		s = load(path)
	streams[name] = s
	return s

func _variants(name: String) -> Array:
	var key := "#" + name
	if streams.has(key):
		return streams[key]
	var list := []
	var s := _stream(name)
	if s:
		list.append(s)
	var i := 0
	while true:
		var v := _stream(name + str(i))
		if v == null:
			break
		list.append(v)
		i += 1
	streams[key] = list
	return list

func play(name: String, vol_db := 0.0, pitch := 1.0, min_gap := 0.04) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(last_play.get(name, -1.0)) < min_gap:
		return
	last_play[name] = now
	var list := _variants(name)
	if list.is_empty():
		return
	var vol: float = Game.settings.sfx
	if vol <= 0.01:
		return
	for p in pool:
		if not p.playing:
			p.stream = list[randi() % list.size()]
			p.volume_db = vol_db + linear_to_db(vol)
			p.pitch_scale = pitch * randf_range(0.94, 1.06)
			p.play()
			return

## Looping sounds (melt, drill, engine, heater, wind). Fades volume toward on/off.
func set_loop(name: String, on: bool, vol := 1.0) -> void:
	if not loops.has(name):
		if not on:
			return
		var s := _stream(name)
		if s == null:
			return
		if s is AudioStreamWAV:
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD
			s.loop_end = int(s.get_length() * s.mix_rate)
		var p := AudioStreamPlayer.new()
		p.stream = s
		p.volume_db = -60.0
		add_child(p)
		p.play()
		loops[name] = { "p": p, "target": 0.0 }
	loops[name].target = vol if on else 0.0

func _process(delta: float) -> void:
	var sv: float = Game.settings.sfx
	for name in loops:
		var l: Dictionary = loops[name]
		var p: AudioStreamPlayer = l.p
		var cur := db_to_linear(p.volume_db)
		var want: float = l.target * sv
		cur = move_toward(cur, want, delta * 2.5)
		p.volume_db = linear_to_db(max(cur, 0.0001))
		if cur <= 0.001 and p.playing and l.target == 0.0:
			p.stream_paused = true
		elif cur > 0.001 and p.stream_paused:
			p.stream_paused = false
	if bird_rate > 0.0:
		bird_t -= delta * bird_rate
		if bird_t <= 0.0:
			bird_t = randf_range(3.0, 9.0)
			play("bird", -6.0)

func _next_music() -> void:
	music_idx = (music_idx % 2) + 1
	var s := _stream("music" + str(music_idx))
	if s == null:
		return
	music.stream = s
	_apply_volume()
	music.play()

func _apply_volume() -> void:
	var mv: float = Game.settings.music
	music.volume_db = linear_to_db(max(mv * 0.8, 0.0001))
	music.stream_paused = mv <= 0.01

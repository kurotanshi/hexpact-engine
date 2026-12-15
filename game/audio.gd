extends Node

const Cues = preload("audio_cues.gd")
const Style = preload("battle/skin.gd")
const BUSES := {"master_volume":"Master","music":"Music","effects":"Sfx","ui_volume":"Ui"}
var table: Dictionary = Style.Pack.dictionary("audio.json")
var limiter := Cues.new()
var tracks: Array[AudioStreamPlayer] = []
var voices: Array[AudioStreamPlayer] = []
var clips: Dictionary[String,AudioStream] = {}
var current := ""
var following := ""
var active := 0
var unlocked := not OS.has_feature("web") and DisplayServer.get_name()!="headless"
var dialogue := false
var duck := 0.0
var gains: Array[float] = [0.0,0.0]

func _ready() -> void:
	for i: int in 2:
		var track := player("Music")
		tracks.append(track)
		track.finished.connect(ended.bind(track))
	for i: int in 8:
		voices.append(player("Sfx"))
	set_process_input(OS.has_feature("web") and not unlocked)

func player(bus: String) -> AudioStreamPlayer:
	var voice := AudioStreamPlayer.new()
	voice.bus = bus
	voice.playback_type = AudioServer.PLAYBACK_TYPE_SAMPLE if OS.has_feature("web") and bus=="Sfx" else AudioServer.PLAYBACK_TYPE_STREAM
	add_child(voice)
	return voice

func apply(prefs: Dictionary) -> void:
	for key: String in BUSES:
		var bus := AudioServer.get_bus_index(BUSES[key])
		AudioServer.set_bus_volume_linear(bus,prefs[key]/100.0)
	AudioServer.set_bus_mute(0,prefs.mute)

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index not in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_MIDDLE,MOUSE_BUTTON_RIGHT]:
		return
	if (event is InputEventKey or event is InputEventMouseButton or event is InputEventScreenTouch) and event.is_pressed():
		unlocked = true
		set_process_input(false)
		start()

func stream(id: String, is_music: bool) -> AudioStream:
	var path := Cues.path(id,is_music)
	return null if path.is_empty() else load(path)

func play(id: String) -> void:
	if not unlocked or not limiter.allow(id,Time.get_ticks_msec()):
		return
	if not clips.has(id):
		clips[id] = stream(id,false)
	var clip: AudioStream = clips[id]
	if not clip:
		return
	var free_voice: AudioStreamPlayer
	for voice: AudioStreamPlayer in voices:
		if not voice.playing:
			free_voice = voice
		elif voice.stream==clip:
			return
	if free_voice:
		free_voice.stream = clip
		free_voice.bus = "Ui" if id.begins_with("ui_") or id=="dialogue_advance" else "Sfx"
		free_voice.play()

func music(id: String, next: String = "") -> void:
	following = next
	if current==id:
		return
	current = id
	if unlocked:
		start()

func stage(id: String, phase: String, skirmish: bool = false) -> void:
	music(Cues.resolve(table,id,phase,skirmish))

func start() -> void:
	active = 1-active
	var track := tracks[active]
	track.stop()
	if current.is_empty():
		return
	var song := stream(current,true) as AudioStreamOggVorbis
	if not song:
		current = ""
		music(following)
		return
	song.loop = table.get("music",{}).get(current,{}).get("loop",current not in ["victory","defeat"])
	track.stream = song
	gains[active] = 0.0
	track.volume_db = -80.0
	track.play()

func ended(track: AudioStreamPlayer) -> void:
	if track==tracks[active]:
		current = ""
		music(following)

func _process(delta: float) -> void:
	duck = move_toward(duck,-6.0 if dialogue else 0.0,delta*30)
	for i: int in tracks.size():
		if tracks[i].playing:
			gains[i] = move_toward(gains[i],1.0 if i==active else 0.0,delta)
			tracks[i].volume_db = linear_to_db(maxf(gains[i],0.0001))+duck
			if i!=active and gains[i]==0:
				tracks[i].stop()

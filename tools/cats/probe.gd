extends Node
# For the test only: ?phase1 goes straight to the first phase; tells the page where song and animation are
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if str(JavaScriptBridge.eval("location.search")).contains("phase1"):
		Global.options.god_mode = true
		await get_tree().create_timer(1.0).timeout
		SceneLoader.change_scene(load("uid://ddmjcvocbt7r1"))
func _process(_delta: float) -> void:
	var told := -1.0
	if Music.current_song and Music.music[Music.current_song]:
		told = Music.music[Music.current_song].get_playback_position()
	JavaScriptBridge.eval("(window.probe??=[]).push([performance.now()/1000,%f,%f,%d,'%s'])" % [told, Music.current_position, Engine.get_frames_per_second(), str(get_tree().current_scene.name) if get_tree().current_scene else ""])

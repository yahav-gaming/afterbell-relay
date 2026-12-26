extends SceneTree
## Runs the meeting point of the multiplayer mode by itself (decision 071), with no game:
##   godot --headless --script relay_main.gd
## It needs only mp_relay_server.gd: next to this file (on the server) or in its place in the
## project. The port is 8080, or the PORT the hosting service gives.

func _initialize() -> void:
	var here: String = (get_script() as Script).resource_path.get_base_dir()
	var file := here.path_join("mp_relay_server.gd")
	if not FileAccess.file_exists(file):
		file = here.path_join("../../scripts/multiplayer/mp_relay_server.gd")
	var script: Script = load(file)
	if script == null:
		printerr("mp_relay_server.gd was not found")
		quit(1)
		return
	var port := int(OS.get_environment("PORT")) if OS.get_environment("PORT") != "" else 8080
	var server: Node = script.new()
	root.add_child(server)
	var err: Error = server.start(port)
	if err != OK:
		printerr("could not listen on port %d (error %d)" % [port, err])
		quit(1)
		return
	Engine.max_fps = 30
	print("Afterbell meeting point: listening on port %d" % port)

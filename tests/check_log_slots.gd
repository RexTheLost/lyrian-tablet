extends SceneTree
## Two copies at once (manual check): run this twice side by side; each prints its own log slot.
func _init() -> void:
	AppLog.start("slot-test")
	print("SLOT ", AppLog.slot, " ", AppLog.path().get_file())
	await create_timer(10.0).timeout
	AppLog.heartbeat()
	AppLog.finish()
	print("PIDFILE_GONE ", not FileAccess.file_exists(AppLog.pid_path()))
	quit()

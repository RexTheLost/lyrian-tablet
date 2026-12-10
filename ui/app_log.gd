class_name AppLog
extends Logger
## The program's own log file (the engine's file log is off: it would write to AppData on C:).
## logs/lyrian-tablet.log next to the exe (saves/logs while developing; the app's own folder on
## Android). Every engine message and error goes in, flushed line by line, so a crash still leaves
## the last lines behind. A clean exit ends the file with CLEAN_END; if the old file has no such
## line at the next start, the last run crashed: it's kept as last-crash.log and a report sends
## its tail along (report_box.gd).

const CLEAN_END := "=== closed normally"
const MAX_LINES := 4000      # a runaway error loop can't fill the disk

static var instance: AppLog = null
static var crashed_last_time := false

var _file: FileAccess
var _lines := 0
var _lock := Mutex.new()


static func dir() -> String:
	if OS.get_name() == "Android":
		return OS.get_user_data_dir().path_join("logs")
	if OS.has_feature("template"):
		return OS.get_executable_path().get_base_dir().path_join("logs")
	return ProjectSettings.globalize_path("res://saves/logs")


static func path() -> String:
	return dir().path_join("lyrian-tablet.log")


static func crash_path() -> String:
	return dir().path_join("last-crash.log")


## Starts logging (once). Called by the Session autoload at start-up.
static func start(version: String) -> void:
	if instance != null:
		return
	DirAccess.make_dir_recursive_absolute(dir())
	var old := path()
	if FileAccess.file_exists(old):
		var txt := FileAccess.get_file_as_string(old)
		if txt.strip_edges() != "" and not txt.strip_edges().ends_with(CLEAN_END):
			crashed_last_time = true
			DirAccess.copy_absolute(old, crash_path())
		DirAccess.copy_absolute(old, dir().path_join("lyrian-tablet.old.log"))
	instance = AppLog.new()
	instance._file = FileAccess.open(old, FileAccess.WRITE)
	instance._write("=== Lyrian Tablet %s, %s %s, started %s" % [version, OS.get_name(), OS.get_version(),
		Time.get_datetime_string_from_system(false, true)])
	OS.add_logger(instance)


## Writes the clean-exit line (the next start then knows this run didn't crash).
static func finish() -> void:
	if instance == null:
		return
	instance._lock.lock()
	if instance._file:
		# The final marker has its own slot, even after ordinary messages hit MAX_LINES.
		instance._file.store_line("[%s] %s" % [Time.get_time_string_from_system(), CLEAN_END])
		instance._file.close()
		instance._file = null
	instance._lock.unlock()


## The last `n` lines of the crashed run's log ("" when the last run ended normally).
static func crash_tail(n := 60, max_chars := 4000) -> String:
	if not crashed_last_time or not FileAccess.file_exists(crash_path()):
		return ""
	var lines := FileAccess.get_file_as_string(crash_path()).split("\n")
	var tail := "\n".join(lines.slice(maxi(0, lines.size() - n)))
	return tail.right(max_chars)


func _write(line: String) -> void:
	_lock.lock()
	if _file and _lines < MAX_LINES:
		_file.store_line("[%s] %s" % [Time.get_time_string_from_system(), line])
		_file.flush()
		_lines += 1
		if _lines == MAX_LINES:
			_file.store_line("=== log full; later messages are dropped")
			_file.flush()
	_lock.unlock()


func _log_message(message: String, error: bool) -> void:
	_write(("ERR " if error else "") + message.strip_edges())


func _log_error(function: String, file: String, line: int, code: String, rationale: String, editor_notify: bool,
		error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
	var kind: String = ["ERROR", "WARNING", "SCRIPT ERROR", "SHADER ERROR"][clampi(error_type, 0, 3)]
	var text := "%s: %s (%s:%d %s)" % [kind, rationale if rationale != "" else code, file, line, function]
	for bt in script_backtraces:
		text += "\n" + bt.format(2, 0)
	_write(text)

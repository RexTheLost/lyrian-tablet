class_name AppLog
extends Logger
## The program's own log file (the engine's file log is off: it would write to AppData on C:).
## logs/lyrian-tablet.log next to the exe (saves/logs while developing; the app's own folder on
## Android). Every engine message and error goes in, flushed line by line, so a crash still leaves
## the last lines behind. A clean exit ends the file with CLEAN_END; if the old file has no such
## line at the next start, the last run crashed: it's kept as last-crash.log and the report box
## offers to send its tail along (report_box.gd; the player can untick it).
## Privacy: the user's home folder, account name and the program folder are replaced by <home>,
## <user> and <app> before anything is written (scrub()).
## Two copies running at once: each takes its own slot (lyrian-tablet.log, lyrian-tablet-2.log ...)
## marked by a .pid file that the running copy refreshes every HEARTBEAT seconds (Session's timer
## calls heartbeat()); a marker older than STALE seconds is free. (OS.is_process_running can't be
## used: on Windows it only knows processes this one started.) So the second copy never empties the
## first one's log or calls it a crash.

const CLEAN_END := "=== closed normally"
const MAX_LINES := 4000      # a runaway error loop can't fill the disk
const SLOTS := 8
const HEARTBEAT := 10.0
const STALE := 30

static var instance: AppLog = null
static var crashed_last_time := false
static var slot := 1
static var _scrub: Array = []      # [[text, replacement], ...] longest first
static var _user_re: RegEx = null  # the account name as a path piece (any case, 8.3 short form, %-encoded)

var _file: FileAccess
var _lines := 0
var _lock := Mutex.new()


static func dir() -> String:
	if OS.get_name() == "Android":
		return OS.get_user_data_dir().path_join("logs")
	if OS.has_feature("template"):
		return OS.get_executable_path().get_base_dir().path_join("logs")
	return ProjectSettings.globalize_path("res://saves/logs")


static func _name(n: int) -> String:
	return "lyrian-tablet" if n == 1 else "lyrian-tablet-%d" % n


static func path() -> String:
	return dir().path_join(_name(slot) + ".log")


static func pid_path(n := slot) -> String:
	return dir().path_join(_name(n) + ".pid")


static func crash_path() -> String:
	return dir().path_join("last-crash.log")


## A slot is free when no running copy has refreshed its .pid file lately.
static func _slot_free(n: int) -> bool:
	var p := pid_path(n)
	if not FileAccess.file_exists(p):
		return true
	if FileAccess.get_file_as_string(p).strip_edges().to_int() == OS.get_process_id():
		return true
	return int(Time.get_unix_time_from_system()) - FileAccess.get_modified_time(p) > STALE


## Rewrites this copy's .pid file so another copy starting now sees the slot is taken.
static func heartbeat() -> void:
	if instance == null:
		return
	var pf := FileAccess.open(pid_path(), FileAccess.WRITE)
	if pf:
		pf.store_string(str(OS.get_process_id()))
		pf.close()


## Starts logging (once). Called by the Session autoload at start-up.
static func start(version: String) -> void:
	if instance != null:
		return
	DirAccess.make_dir_recursive_absolute(dir())
	_build_scrub()
	slot = 1
	for n in range(1, SLOTS + 1):
		if _slot_free(n):
			slot = n
			break
	var old := path()
	if FileAccess.file_exists(old):
		var txt := FileAccess.get_file_as_string(old)
		if txt.strip_edges() != "" and not txt.strip_edges().ends_with(CLEAN_END):
			crashed_last_time = true
			DirAccess.copy_absolute(old, crash_path())
		DirAccess.copy_absolute(old, dir().path_join(_name(slot) + ".old.log"))
	instance = AppLog.new()
	instance._file = FileAccess.open(old, FileAccess.WRITE)
	instance._write("=== Lyrian Tablet %s, %s %s, started %s%s" % [version, OS.get_name(), OS.get_version(),
		Time.get_datetime_string_from_system(false, true), "" if slot == 1 else " (copy %d running at once)" % slot])
	OS.add_logger(instance)
	heartbeat()


## Writes the clean-exit line (the next start then knows this run didn't crash) and frees the slot.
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
	DirAccess.remove_absolute(pid_path())


## The last `n` lines of the crashed run's log ("" when the last run ended normally). Scrubbed
## again here, for logs written by 0.28.15 before scrubbing existed.
static func crash_tail(n := 60, max_chars := 4000) -> String:
	if not crashed_last_time or not FileAccess.file_exists(crash_path()):
		return ""
	if _scrub.is_empty():
		_build_scrub()
	var lines := FileAccess.get_file_as_string(crash_path()).split("\n")
	var tail := "\n".join(lines.slice(maxi(0, lines.size() - n)))
	return scrub(tail).right(max_chars)


## What gets hidden: the program folder, the user's home folder and the account name, in both
## slash styles (Windows paths show up with either).
static func _build_scrub() -> void:
	var pairs := []
	var bs := char(92)
	var add := func(p: String, rep: String) -> void:
		p = p.strip_edges().trim_suffix("/").trim_suffix(bs)
		if p.length() < 3:
			return
		for v in [p, p.replace(bs, "/"), p.replace("/", bs)]:
			pairs.append([v, rep])
			pairs.append([v.replace(" ", "%20"), rep])      # a file:/// link
		pairs.append([p.uri_encode(), rep])                # a fully %-encoded path (C%3A%5CUsers%5C...)
		pairs.append([p.replace(bs, "/").uri_encode(), rep])
	if OS.has_feature("template"):
		add.call(OS.get_executable_path().get_base_dir(), "<app>")
	add.call(ProjectSettings.globalize_path("res://"), "<app>")
	add.call(OS.get_user_data_dir(), "<userdata>")
	for env in ["USERPROFILE", "HOME"]:
		add.call(OS.get_environment(env), "<home>")
	pairs.sort_custom(func(a, b): return str(a[0]).length() > str(b[0]).length())
	# the account name last, and only as a whole path piece (".../Max/...", "%5CMax", "\\MAX~1"), in any
	# case (Windows folders ignore it), so "max_hp" and ".../Maxwell/..." are left alone
	var names := []
	for env in ["USERNAME", "USER"]:
		var u := OS.get_environment(env).strip_edges()
		if u.length() >= 2:
			for v in [u, u.uri_encode(), u.replace(" ", "%20")]:
				if not names.has(_re_quote(v)):
					names.append(_re_quote(v))
			# the 8.3 short name Windows also uses (first six letters or digits, "~", a number)
			var short := RegEx.create_from_string("[^A-Za-z0-9]").sub(u, "", true).left(6)
			if short.length() >= 2 and not names.has(_re_quote(short) + "~[0-9]+"):
				names.append(_re_quote(short) + "~[0-9]+")
	_user_re = null
	if not names.is_empty():
		_user_re = RegEx.create_from_string("(?i)(/|\\\\|%2F|%5C)(?:" + "|".join(names) + ")(?=$|[^A-Za-z0-9_~-])")
	_scrub = pairs


static func _re_quote(t: String) -> String:
	return RegEx.create_from_string("([\\\\.^$|?*+()\\[\\]{}])").sub(t, "\\$1", true)


static func scrub(s: String) -> String:
	for p in _scrub:
		s = s.replacen(str(p[0]), str(p[1]))      # folders: Windows ignores case
	if _user_re != null:
		s = _user_re.sub(s, "$1<user>", true)
	return s


func _write(line: String) -> void:
	line = scrub(line)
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

extends SceneTree
## The crash-log scrub (ui/app_log.gd) with made-up account names: the name in another case, as a
## Windows 8.3 short name, and in %-encoded paths and file links. Ordinary words stay. The real
## environment is put back at the end. Private build, step 2 of the 0.28.17 port (2026-12-13).

var passed := 0
var failed := 0


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


func _initialize() -> void:
	var saved := {}
	for k in ["USERNAME", "USER", "USERPROFILE", "HOME"]:
		saved[k] = OS.get_environment(k)
	run()
	for k in saved:
		OS.set_environment(k, saved[k])
	AppLog._build_scrub()
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func as_user(name: String, home: String) -> void:
	OS.set_environment("USERNAME", name)
	OS.set_environment("USER", "")
	OS.set_environment("USERPROFILE", home)
	OS.set_environment("HOME", "")
	AppLog._build_scrub()


func hidden(s: String, secret: String, label: String) -> void:
	var out := AppLog.scrub(s)
	check(not out.to_lower().contains(secret.to_lower()) and out.contains("<"), "%s: %s -> %s" % [label, s, out])


func run() -> void:
	as_user("Quillon", "Q:\\Accounts\\Quillon")
	# what already worked stays working
	hidden("D:/games/Quillon/lt.exe", "Quillon", "exact name in a path")
	hidden("open Q:\\Accounts\\Quillon\\map.png", "Quillon", "home folder")
	# the name in another case, outside the home folder
	hidden("D:/games/quillon/lt.exe", "quillon", "lower-case name in a path")
	hidden("D:\\GAMES\\QUILLON\\lt.exe", "quillon", "upper-case name in a path")
	# the 8.3 short name
	hidden("C:\\Users\\QUILLO~1\\AppData\\Local\\Temp\\x.log", "QUILLO~1", "8.3 short name")
	hidden("C:/Users/quillo~2/x.log", "quillo~2", "8.3 short name, lower case, slashes")
	# %-encoded paths and file links
	hidden("file:///D:/games/Quillon/lt.exe", "Quillon", "file link")
	hidden("C%3A%5CUsers%5CQuillon%5Cx.png", "Quillon", "%-encoded path (backslashes)")
	hidden("C%3A%2FUsers%2Fquillon%2Fx.png", "quillon", "%-encoded path (slashes, lower case)")
	hidden("Q%3A%5CAccounts%5CQuillon%5Cmap.png", "Accounts", "%-encoded home folder")
	# ordinary words are left alone
	check(AppLog.scrub("max_hp quillon_count") == "max_hp quillon_count", "a word that only contains the name is left alone")
	check(AppLog.scrub("D:/games/Quillons/lt.exe") == "D:/games/Quillons/lt.exe", "a longer folder name that starts with the name is left alone")
	check(AppLog.scrub("D:/games/Quillon_old/lt.exe") == "D:/games/Quillon_old/lt.exe", "a name_with_more folder is left alone")
	# a name with a space
	as_user("Ann Bo", "Q:\\Accounts\\Ann Bo")
	hidden("file:///Q:/Accounts/Ann%20Bo/map.png", "Ann%20Bo", "file link to the home folder with a space")
	hidden("D:/games/Ann%20Bo/lt.exe", "Ann%20Bo", "a %20 name outside the home folder")
	hidden("D:\\ANN BO\\lt.exe", "ann bo", "a spaced name in another case")
	hidden("C:\\Users\\ANNBO~1\\x.log", "ANNBO~1", "8.3 short name of a spaced name")

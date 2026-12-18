class_name PdfReader
extends RefCounted
## Reads the character data hidden inside character-sheet PDFs (no page drawing):
## - Lyrian Tablet's own PDFs: the character .json attachment (PdfWriter SHEET_KEY).
## - VerboseBard's Lyrian Chronicles builder PDFs: the character state in hidden form fields
##   (_LyrianStateManifest + _LyrianStateChunk_0001..., LYRIAN_STATE_V2, gzip+base64 or plain
##   base64; older ones: one _LyrianState field between %%LYRIAN_STATE_BEGIN%% markers).
## Streams may be Flate-compressed and objects may sit in compressed object streams (pdf-lib).

var bytes: PackedByteArray
var hex := ""            # bytes as hex text: native, fast searching for ASCII markers
var _text := ""          # every object's text (outside streams + inside object streams)


static func open(path: String) -> PdfReader:
	var r := PdfReader.new()
	r.bytes = FileAccess.get_file_as_bytes(path)
	r.hex = r.bytes.hex_encode()
	return r


static func from_bytes(b: PackedByteArray) -> PdfReader:
	var r := PdfReader.new()
	r.bytes = b
	r.hex = b.hex_encode()
	return r


func is_pdf() -> bool:
	return bytes.size() > 8 and bytes.slice(0, 5).get_string_from_ascii() == "%PDF-"


## Byte index of the next `ascii` at or after byte `from` (-1 if none).
func find(ascii: String, from := 0) -> int:
	var h := ascii.to_ascii_buffer().hex_encode()
	var at := from * 2
	while true:
		at = hex.find(h, at)
		if at < 0:
			return -1
		if at % 2 == 0:
			return at / 2
		at += 1
	return -1


func rfind(ascii: String, before: int) -> int:
	var h := ascii.to_ascii_buffer().hex_encode()
	var at := before * 2
	while at >= 0:
		at = hex.rfind(h, at)
		if at < 0:
			return -1
		if at % 2 == 0:
			return at / 2
		at -= 1
	return -1


func ascii(from: int, to: int) -> String:
	return bytes.slice(from, to).get_string_from_ascii()


## Every stream: [{dict: String, start: int, end: int}] (data = bytes[start..end)).
func streams() -> Array:
	var out := []
	var at := 0
	while true:
		var s := find("stream", at)
		if s < 0:
			break
		# skip "endstream"
		if s >= 3 and ascii(s - 3, s) == "end":
			at = s + 6
			continue
		var data_start := s + 6
		if data_start < bytes.size() and bytes[data_start] == 13:
			data_start += 1
		if data_start < bytes.size() and bytes[data_start] == 10:
			data_start += 1
		var dict_start := rfind("<<", s)
		var obj := rfind(" obj", s)
		if obj > dict_start:
			dict_start = obj
		var d := ascii(maxi(dict_start, 0), s)
		var e := -1
		var lm := RegEx.create_from_string("/Length\\s+(\\d+)(?!\\s+\\d+\\s+R)").search(d)
		if lm:
			e = data_start + int(lm.get_string(1))
			if e > bytes.size() or find("endstream", e) - e > 4:
				e = -1
		if e < 0:
			e = find("endstream", data_start)
			if e < 0:
				break
			while e > data_start and (bytes[e - 1] == 10 or bytes[e - 1] == 13):
				e -= 1
		out.append({"dict": d, "start": data_start, "end": e})
		at = e + 1
	return out


static func inflate(data: PackedByteArray) -> PackedByteArray:
	if data.is_empty():
		return data
	var out := data.decompress_dynamic(64 * 1024 * 1024, FileAccess.COMPRESSION_DEFLATE)
	if out.is_empty() and data.size() > 2:
		# raw deflate without the zlib header: wrap it
		var z := PackedByteArray([0x78, 0x9c])
		z.append_array(data)
		out = z.decompress_dynamic(64 * 1024 * 1024, FileAccess.COMPRESSION_DEFLATE)
	return out


func stream_data(s: Dictionary) -> PackedByteArray:
	var raw := bytes.slice(int(s.start), int(s.end))
	if "/FlateDecode" in str(s.dict):
		return inflate(raw)
	return raw


## All object text: the file outside its streams, plus the contents of object streams.
func object_text() -> String:
	if _text != "":
		return _text
	var parts := PackedStringArray()
	var at := 0
	for s in streams():
		parts.append(ascii(at, int(s.start)))
		if "/ObjStm" in str(s.dict):
			parts.append(stream_data(s).get_string_from_ascii())
		at = int(s.end)
	parts.append(ascii(at, bytes.size()))
	_text = "\n".join(parts)
	return _text


# ---------------------------------------------------------------- Lyrian Tablet's own PDFs

## The character file attached by PdfWriter (a Dictionary), or {} if this PDF has none.
func lyrian_sheet() -> Dictionary:
	for s in streams():
		if PdfWriter.SHEET_KEY in str(s.dict):
			var d = JSON.parse_string(stream_data(s).get_string_from_utf8())
			if d is Dictionary:
				return d
	return {}


# ---------------------------------------------------------------- PDF strings and form fields

## A PDF string token at `i` in `t` ("(...)" or "<hex>") -> [text, end index], or ["", -1].
static func read_string(t: String, i: int) -> Array:
	while i < t.length() and t[i] in " \r\n\t":
		i += 1
	if i >= t.length():
		return ["", -1]
	if t[i] == "(":
		var depth := 1
		var out := PackedByteArray()
		i += 1
		while i < t.length() and depth > 0:
			var c := t[i]
			if c == "\\" and i + 1 < t.length():
				var n := t[i + 1]
				i += 2
				match n:
					"n": out.append(10)
					"r": out.append(13)
					"t": out.append(9)
					"b": out.append(8)
					"f": out.append(12)
					"\n", "\r":
						pass
					_:
						if n >= "0" and n <= "7":
							var oct := n
							while oct.length() < 3 and i < t.length() and t[i] >= "0" and t[i] <= "7":
								oct += t[i]
								i += 1
							out.append(_oct(oct))
						else:
							out.append_array(n.to_utf8_buffer())
				continue
			if c == "(":
				depth += 1
			elif c == ")":
				depth -= 1
				if depth == 0:
					i += 1
					break
			out.append_array(c.to_utf8_buffer())
			i += 1
		return [_decode_text(out), i]
	if t[i] == "<" and (i + 1 >= t.length() or t[i + 1] != "<"):
		var e := t.find(">", i)
		if e < 0:
			return ["", -1]
		var h := ""
		for ch in t.substr(i + 1, e - i - 1):
			if ch in "0123456789abcdefABCDEF":
				h += ch
		if h.length() % 2 == 1:
			h += "0"
		return [_decode_text(h.hex_decode()), e + 1]
	return ["", -1]


static func _oct(s: String) -> int:
	var n := 0
	for ch in s:
		n = n * 8 + int(ch)
	return n & 255


## PDF text strings: UTF-16BE with a byte-order mark, else bytes (UTF-8 or Latin-1).
static func _decode_text(b: PackedByteArray) -> String:
	if b.size() >= 2 and b[0] == 0xFE and b[1] == 0xFF:
		var s := ""
		var i := 2
		while i + 1 < b.size():
			var u := (b[i] << 8) | b[i + 1]
			i += 2
			if u >= 0xD800 and u <= 0xDBFF and i + 1 < b.size():
				var lo := (b[i] << 8) | b[i + 1]
				i += 2
				u = 0x10000 + ((u - 0xD800) << 10) + (lo - 0xDC00)
			s += String.chr(u)
		return s
	var u8 := b.get_string_from_utf8()
	return u8 if u8 != "" or b.is_empty() else b.get_string_from_ascii()


## Form field values by name: {field name: value} for every field dictionary with /T and /V.
func fields(names_starting := "") -> Dictionary:
	var t := object_text()
	var out := {}
	var at := 0
	while true:
		var p := t.find("/T", at)
		if p < 0:
			break
		at = p + 2
		if p + 2 < t.length() and not t[p + 2] in " (<\r\n\t":
			continue        # /Type, /TU, /Tx...
		var nm: Array = read_string(t, p + 2)
		if int(nm[1]) < 0 or (names_starting != "" and not str(nm[0]).begins_with(names_starting)):
			continue
		var lo := _dict_start(t, p)
		var hi := _dict_end(t, p)
		if lo < 0 or hi < 0:
			continue
		var d := t.substr(lo, hi - lo)
		var v := d.find("/V")
		while v >= 0 and v + 2 < d.length() and not d[v + 2] in " (<\r\n\t":
			v = d.find("/V", v + 2)
		if v < 0:
			continue
		var val: Array = read_string(d, v + 2)
		if int(val[1]) >= 0:
			out[str(nm[0])] = str(val[0])
	return out


## The "<<" opening the dictionary that contains position p (strings without << >> assumed).
static func _dict_start(t: String, p: int) -> int:
	var depth := 0
	var i := p
	while i > 0:
		i -= 1
		if i > 0 and t[i] == "<" and t[i - 1] == "<":
			if depth == 0:
				return i - 1
			depth -= 1
			i -= 1
		elif i > 0 and t[i] == ">" and t[i - 1] == ">":
			depth += 1
			i -= 1
	return -1


static func _dict_end(t: String, p: int) -> int:
	var depth := 0
	var i := p
	while i + 1 < t.length():
		if t[i] == "(":
			# skip a literal string
			var r: Array = read_string(t, i)
			if int(r[1]) > i:
				i = int(r[1])
				continue
		if t[i] == "<" and t[i + 1] == "<":
			depth += 1
			i += 2
			continue
		if t[i] == ">" and t[i + 1] == ">":
			if depth == 0:
				return i + 2
			depth -= 1
			i += 2
			continue
		i += 1
	return -1


# ---------------------------------------------------------------- VerboseBard's builder PDFs

const VB_MANIFEST := "_LyrianStateManifest"
const VB_CHUNK := "_LyrianStateChunk_"
const VB_LEGACY := "_LyrianState"
const VB_BEGIN := "%%LYRIAN_STATE_BEGIN%%"
const VB_END := "%%LYRIAN_STATE_END%%"


## The builder's saved character state (a Dictionary), or {} if this PDF doesn't carry one.
func vb_state() -> Dictionary:
	var f := fields("_LyrianState")
	var text := ""
	if f.has(VB_MANIFEST):
		var man = JSON.parse_string(str(f[VB_MANIFEST]))
		if man is Dictionary and str(man.get("format", "")) == "LYRIAN_STATE_V2":
			var joined := ""
			for i in int(man.get("chunkCount", 0)):
				joined += str(f.get("%s%04d" % [VB_CHUNK, i + 1], ""))
			text = decode_vb_text(joined, str(man.get("encoding", "")))
	if text == "" and f.has(VB_LEGACY):
		var raw := str(f[VB_LEGACY])
		var a := raw.find(VB_BEGIN)
		var b := raw.find(VB_END)
		if a >= 0 and b > a:
			text = raw.substr(a + VB_BEGIN.length(), b - a - VB_BEGIN.length())
	if text == "":
		return {}
	var d = JSON.parse_string(text)
	return d if d is Dictionary else {}


static func decode_vb_text(data: String, encoding: String) -> String:
	var raw := Marshalls.base64_to_raw(data.strip_edges())
	if encoding == "plain-base64":
		return raw.get_string_from_utf8()
	if encoding == "gzip-base64":
		return raw.decompress_dynamic(64 * 1024 * 1024, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	return ""

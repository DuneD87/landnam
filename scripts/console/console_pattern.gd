class_name ConsolePattern
extends RefCounted

## Patrones de la consola: con * o ? un argumento es un glob (bear_*); entre barras, una regex
## (/^bear_(head|paw)/).


static func is_pattern(token: String) -> bool:
	return "*" in token or "?" in token or _is_regex(token)


## Las [options] que casan con [pattern] (sin distinguir mayúsculas), ordenadas; null si la regex
## no compila. El glob casa la palabra entera; la regex, en cualquier parte (anclar con ^ y $).
static func matches(pattern: String, options: PackedStringArray) -> Variant:
	var out: Array = []
	if _is_regex(pattern):
		var re := RegEx.new()
		if re.compile("(?i)" + pattern.substr(1, pattern.length() - 2)) != OK:
			return null
		for o in options:
			if re.search(o) != null:
				out.append(o)
	else:
		for o in options:
			if o.matchn(pattern):
				out.append(o)
	out.sort()
	return out


static func _is_regex(token: String) -> bool:
	return token.length() >= 2 and token.begins_with("/") and token.ends_with("/")

extends TableNet
## Keeps what the host tells a player it refused.

var said: Array = []


func toast(_peer: int, text: String) -> void:
	said.append(text)

class_name RoomLock
## O codigo da sala: quem o tem entra. Ele nunca passa pela rede. Cada lado prova que o
## conhece respondendo a um numero sorteado pelo outro, entao uma resposta gravada nao
## serve de novo, e um falso host tambem nao passa.

## Sem letras e numeros que se confundem
const ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const CODE_LENGTH := 6
const NONCE_SIZE := 16
const PROOF_SIZE := 32
## Encarece testar codigos em massa; custa uns 50 ms a quem entra.
const ROUNDS := 20000


static func create_code() -> String:
	var code := ""
	for byte in Crypto.new().generate_random_bytes(CODE_LENGTH):
		code += ALPHABET[byte % ALPHABET.length()]
	return code


## O que o jogador digitou, sem espacos, tracos ou minusculas.
static func clean_code(text: String) -> String:
	var code := ""
	for character in text.left(32).to_upper():
		if character in ALPHABET:
			code += character
	return code.left(CODE_LENGTH)


static func create_nonce() -> PackedByteArray:
	return Crypto.new().generate_random_bytes(NONCE_SIZE)


static func derive_key(code: String, salt: PackedByteArray) -> PackedByteArray:
	var crypto := Crypto.new()
	var secret := code.to_utf8_buffer()
	var key := salt
	for i in ROUNDS:
		key = crypto.hmac_digest(HashingContext.HASH_SHA256, secret, key)
	return key


## who separa a prova do host da do cliente: uma nao pode ser devolvida como a outra.
static func prove(key: PackedByteArray, who: String, host_nonce: PackedByteArray, client_nonce: PackedByteArray) -> PackedByteArray:
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, key, who.to_utf8_buffer() + host_nonce + client_nonce)


static func is_proof(given: PackedByteArray, expected: PackedByteArray) -> bool:
	return given.size() == PROOF_SIZE and Crypto.new().constant_time_compare(expected, given)


## So redes privadas: LAN, o proprio PC e as VPNs de jogo (Radmin 26.x, Hamachi 25.x,
## Tailscale 100.64-127.x). Um endereco da internet aberta nem chega a tentar o codigo.
static func is_private_address(address: String) -> bool:
	var parts := address.trim_prefix("::ffff:").split(".")
	if parts.size() == 4:
		var first := parts[0].to_int()
		var second := parts[1].to_int()
		return first in [10, 25, 26, 127] or (first == 172 and second >= 16 and second <= 31) or (first == 192 and second == 168) \
				or (first == 169 and second == 254) or (first == 100 and second >= 64 and second <= 127)
	var lower := address.to_lower()
	var start := lower.get_slice(":", 0)
	return lower in ["::1", "0:0:0:0:0:0:0:1"] or start.begins_with("fc") or start.begins_with("fd") \
			or (start.length() == 4 and start.substr(0, 3) in ["fe8", "fe9", "fea", "feb"])

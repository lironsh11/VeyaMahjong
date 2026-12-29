class_name Ed25519
extends RefCounted
## Pure GDScript cryptography helpers: Base64URL, SHA-256, RFC 6234 SHA-512,
## RFC 8032 Ed25519 signature verification, deterministic A/B bucketing, and UUIDv4.

const _B64U_CHARS := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"

# SHA-512 initial hash values (split into unsigned 32-bit hi/lo words to avoid signed 64-bit pitfalls).
const _SHA512_H0_HI: Array[int] = [1779033703, 3144134277, 1013904242, 2773480762, 1359893119, 2600822924, 528734635, 1541459225]
const _SHA512_H0_LO: Array[int] = [4089235720, 2227873595, 4271175723, 1595750129, 2917565137, 725511199, 4215389547, 327033209]

# SHA-512 round constants K[0..79] split into unsigned 32-bit hi/lo words.
const _SHA512_K_HI: Array[int] = [
	1116352408, 1899447441, 3049323471, 3921009573, 961987163, 1508970993, 2453635748, 2870763221,
	3624381080, 310598401, 607225278, 1426881987, 1925078388, 2162078206, 2614888103, 3248222580,
	3835390401, 4022224774, 264347078, 604807628, 770255983, 1249150122, 1555081692, 1996064986,
	2554220882, 2821834349, 2952996808, 3210313671, 3336571891, 3584528711, 113926993, 338241895,
	666307205, 773529912, 1294757372, 1396182291, 1695183700, 1986661051, 2177026350, 2456956037,
	2730485921, 2820302411, 3259730800, 3345764771, 3516065817, 3600352804, 4094571909, 275423344,
	430227734, 506948616, 659060556, 883997877, 958139571, 1322822218, 1537002063, 1747873779,
	1955562222, 2024104815, 2227730452, 2361852424, 2428436474, 2756734187, 3204031479, 3329325298,
	3391569614, 3515267271, 3940187606, 4118630271, 116418474, 174292421, 289380356, 460393269,
	685471733, 852142971, 1017036298, 1126000580, 1288033470, 1501505948, 1607167915, 1816402316
]
const _SHA512_K_LO: Array[int] = [
	3609767458, 602891725, 3964484399, 2173295548, 4081628472, 3053834265, 2937671579, 3664609560,
	2734883394, 1164996542, 1323610764, 3590304994, 4068182383, 991336113, 633803317, 3479774868,
	2666613458, 944711139, 2341262773, 2007800933, 1495990901, 1856431235, 3175218132, 2198950837,
	3999719339, 766784016, 2566594879, 3203337956, 1034457026, 2466948901, 3758326383, 168717936,
	1188179964, 1546045734, 1522805485, 2643833823, 2343527390, 1014477480, 1206759142, 344077627,
	1290863460, 3158454273, 3505952657, 106217008, 3606008344, 1432725776, 1467031594, 851169720,
	3100823752, 1363258195, 3750685593, 3785050280, 3318307427, 3812723403, 2003034995, 3602036899,
	1575990012, 1125592928, 2716904306, 442776044, 593698344, 3733110249, 2999351573, 3815920427,
	3928383900, 566280711, 3454069534, 4000239992, 1914138554, 2731055270, 3203993006, 320620315,
	587496836, 1086792851, 365543100, 2618297676, 3409855158, 4234509866, 987167468, 1246189591
]

# Ed25519 16-limb field constants in GF(2^255 - 19).
const _GF0: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
const _GF1: Array[int] = [1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
const _D: Array[int] = [30883, 4953, 19914, 30187, 55467, 16705, 2637, 112, 59544, 30585, 16505, 36039, 65139, 11119, 27886, 20995]
const _D2: Array[int] = [61785, 9906, 39828, 60374, 45398, 33411, 5274, 224, 53552, 61171, 33010, 6542, 64743, 22239, 55772, 9222]
const _I: Array[int] = [41136, 18958, 6951, 50414, 58488, 44335, 6150, 12099, 55207, 15867, 153, 11085, 57099, 20417, 9344, 11139]
const _BX: Array[int] = [54554, 36645, 11616, 51542, 42930, 38181, 51040, 26924, 56412, 64982, 57905, 49316, 21502, 52590, 14035, 8553]
const _BY: Array[int] = [26200, 26214, 26214, 26214, 26214, 26214, 26214, 26214, 26214, 26214, 26214, 26214, 26214, 26214, 26214, 26214]

# Ed25519 subgroup order L (32 bytes, little-endian).
const _L: Array[int] = [
	0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58,
	0xd6, 0x9c, 0xf7, 0xa2, 0xde, 0xf9, 0xde, 0x14,
	0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
	0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10
]


static func base64url_encode(bytes: PackedByteArray) -> String:
	if bytes.is_empty():
		return ""
	var s := Marshalls.raw_to_base64(bytes)
	s = s.replace("+", "-").replace("/", "_")
	while s.ends_with("="):
		s = s.left(s.length() - 1)
	return s


static func base64url_decode_strict(input: String) -> Variant:
	## Strict RFC 4648 Section 5 Base64URL decoder. Returns PackedByteArray or null if invalid.
	if input.is_empty():
		return PackedByteArray()
	var n := input.length()
	var eq_pos := input.find("=")
	if eq_pos >= 0:
		if n % 4 != 0:
			return null
		var pad_len := n - eq_pos
		if pad_len > 2:
			return null
		for i in range(eq_pos, n):
			if input[i] != "=":
				return null
	var core := input.left(eq_pos) if eq_pos >= 0 else input
	if core.is_empty() or (eq_pos < 0 and core.length() % 4 == 1):
		return null
	for i in core.length():
		if _B64U_CHARS.find(core[i]) < 0:
			return null
	var std := core.replace("-", "+").replace("_", "/")
	var rem := std.length() % 4
	if rem == 2:
		std += "=="
	elif rem == 3:
		std += "="
	var raw := Marshalls.base64_to_raw(std)
	if raw.is_empty():
		return null
	return raw


static func base64url_decode(input: String) -> PackedByteArray:
	var res: Variant = base64url_decode_strict(input)
	return res if typeof(res) == TYPE_PACKED_BYTE_ARRAY else PackedByteArray()


static func sha256(data: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	if not data.is_empty():
		ctx.update(data)
	return ctx.finish()


static func sha512(data: PackedByteArray) -> PackedByteArray:
	## Exact RFC 6234 SHA-512 using unsigned 32-bit word pairs (hi, lo) per 64-bit lane.
	var msg := PackedByteArray(data)
	var orig_len := msg.size()
	msg.append(0x80)
	while (msg.size() + 16) % 128 != 0:
		msg.append(0x00)
	# 128-bit big-endian bit length (upper 64 bits = 0).
	for _i in 8:
		msg.append(0x00)
	var bit_hi := (orig_len >> 29) & 0xFFFFFFFF
	var bit_lo := (orig_len << 3) & 0xFFFFFFFF
	msg.append((bit_hi >> 24) & 0xFF)
	msg.append((bit_hi >> 16) & 0xFF)
	msg.append((bit_hi >> 8) & 0xFF)
	msg.append(bit_hi & 0xFF)
	msg.append((bit_lo >> 24) & 0xFF)
	msg.append((bit_lo >> 16) & 0xFF)
	msg.append((bit_lo >> 8) & 0xFF)
	msg.append(bit_lo & 0xFF)

	var h_hi := PackedInt64Array(_SHA512_H0_HI)
	var h_lo := PackedInt64Array(_SHA512_H0_LO)
	var w_hi := PackedInt64Array()
	var w_lo := PackedInt64Array()
	w_hi.resize(80)
	w_lo.resize(80)

	var blocks := msg.size() / 128
	for b in blocks:
		var base := b * 128
		for t in 16:
			var p := base + t * 8
			w_hi[t] = ((int(msg[p]) << 24) | (int(msg[p + 1]) << 16) | (int(msg[p + 2]) << 8) | int(msg[p + 3])) & 0xFFFFFFFF
			w_lo[t] = ((int(msg[p + 4]) << 24) | (int(msg[p + 5]) << 16) | (int(msg[p + 6]) << 8) | int(msg[p + 7])) & 0xFFFFFFFF
		for t in range(16, 80):
			# s0 = rotr(w[t-15], 1) ^ rotr(w[t-15], 8) ^ shr(w[t-15], 7)
			var xh := w_hi[t - 15]
			var xl := w_lo[t - 15]
			var s0_hi := (((xh >> 1) | ((xl << 31) & 0xFFFFFFFF)) ^ ((xh >> 8) | ((xl << 24) & 0xFFFFFFFF)) ^ (xh >> 7)) & 0xFFFFFFFF
			var s0_lo := (((xl >> 1) | ((xh << 31) & 0xFFFFFFFF)) ^ ((xl >> 8) | ((xh << 24) & 0xFFFFFFFF)) ^ ((xl >> 7) | ((xh << 25) & 0xFFFFFFFF))) & 0xFFFFFFFF
			# s1 = rotr(w[t-2], 19) ^ rotr(w[t-2], 61) ^ shr(w[t-2], 6)
			# rotr64(x, 61) -> k = 29: hi = (xl >> 29) | (xh << 3), lo = (xh >> 29) | (xl << 3)
			var yh := w_hi[t - 2]
			var yl := w_lo[t - 2]
			var s1_hi := (((yh >> 19) | ((yl << 13) & 0xFFFFFFFF)) ^ ((yl >> 29) | ((yh << 3) & 0xFFFFFFFF)) ^ (yh >> 6)) & 0xFFFFFFFF
			var s1_lo := (((yl >> 19) | ((yh << 13) & 0xFFFFFFFF)) ^ ((yh >> 29) | ((yl << 3) & 0xFFFFFFFF)) ^ ((yl >> 6) | ((yh << 26) & 0xFFFFFFFF))) & 0xFFFFFFFF

			var sum_lo := w_lo[t - 16] + s0_lo + w_lo[t - 7] + s1_lo
			var carry := sum_lo >> 32
			w_lo[t] = sum_lo & 0xFFFFFFFF
			w_hi[t] = (w_hi[t - 16] + s0_hi + w_hi[t - 7] + s1_hi + carry) & 0xFFFFFFFF

		var a_hi := h_hi[0]; var a_lo := h_lo[0]
		var b_hi := h_hi[1]; var b_lo := h_lo[1]
		var c_hi := h_hi[2]; var c_lo := h_lo[2]
		var d_hi := h_hi[3]; var d_lo := h_lo[3]
		var e_hi := h_hi[4]; var e_lo := h_lo[4]
		var f_hi := h_hi[5]; var f_lo := h_lo[5]
		var g_hi := h_hi[6]; var g_lo := h_lo[6]
		var hh_hi := h_hi[7]; var hh_lo := h_lo[7]

		for t in 80:
			# S1 = rotr(e, 14) ^ rotr(e, 18) ^ rotr(e, 41)  (41 -> 32 + 9)
			var s1e_hi := (((e_hi >> 14) | ((e_lo << 18) & 0xFFFFFFFF)) ^ ((e_hi >> 18) | ((e_lo << 14) & 0xFFFFFFFF)) ^ ((e_lo >> 9) | ((e_hi << 23) & 0xFFFFFFFF))) & 0xFFFFFFFF
			var s1e_lo := (((e_lo >> 14) | ((e_hi << 18) & 0xFFFFFFFF)) ^ ((e_lo >> 18) | ((e_hi << 14) & 0xFFFFFFFF)) ^ ((e_hi >> 9) | ((e_lo << 23) & 0xFFFFFFFF))) & 0xFFFFFFFF
			var ch_hi := ((e_hi & f_hi) ^ ((~e_hi & 0xFFFFFFFF) & g_hi)) & 0xFFFFFFFF
			var ch_lo := ((e_lo & f_lo) ^ ((~e_lo & 0xFFFFFFFF) & g_lo)) & 0xFFFFFFFF
			var t1_lo := hh_lo + s1e_lo + ch_lo + _SHA512_K_LO[t] + w_lo[t]
			var t1_c := t1_lo >> 32
			t1_lo &= 0xFFFFFFFF
			var t1_hi := (hh_hi + s1e_hi + ch_hi + _SHA512_K_HI[t] + w_hi[t] + t1_c) & 0xFFFFFFFF

			# S0 = rotr(a, 28) ^ rotr(a, 34) ^ rotr(a, 39)  (34 -> 32 + 2, 39 -> 32 + 7)
			var s0a_hi := (((a_hi >> 28) | ((a_lo << 4) & 0xFFFFFFFF)) ^ ((a_lo >> 2) | ((a_hi << 30) & 0xFFFFFFFF)) ^ ((a_lo >> 7) | ((a_hi << 25) & 0xFFFFFFFF))) & 0xFFFFFFFF
			var s0a_lo := (((a_lo >> 28) | ((a_hi << 4) & 0xFFFFFFFF)) ^ ((a_hi >> 2) | ((a_lo << 30) & 0xFFFFFFFF)) ^ ((a_hi >> 7) | ((a_lo << 25) & 0xFFFFFFFF))) & 0xFFFFFFFF
			var maj_hi := ((a_hi & b_hi) ^ (a_hi & c_hi) ^ (b_hi & c_hi)) & 0xFFFFFFFF
			var maj_lo := ((a_lo & b_lo) ^ (a_lo & c_lo) ^ (b_lo & c_lo)) & 0xFFFFFFFF
			var t2_lo := s0a_lo + maj_lo
			var t2_c := t2_lo >> 32
			t2_lo &= 0xFFFFFFFF
			var t2_hi := (s0a_hi + maj_hi + t2_c) & 0xFFFFFFFF

			hh_hi = g_hi; hh_lo = g_lo
			g_hi = f_hi; g_lo = f_lo
			f_hi = e_hi; f_lo = e_lo
			var de_lo := d_lo + t1_lo
			e_lo = de_lo & 0xFFFFFFFF
			e_hi = (d_hi + t1_hi + (de_lo >> 32)) & 0xFFFFFFFF
			d_hi = c_hi; d_lo = c_lo
			c_hi = b_hi; c_lo = b_lo
			b_hi = a_hi; b_lo = a_lo
			var na_lo := t1_lo + t2_lo
			a_lo = na_lo & 0xFFFFFFFF
			a_hi = (t1_hi + t2_hi + (na_lo >> 32)) & 0xFFFFFFFF

		var vals_hi := [a_hi, b_hi, c_hi, d_hi, e_hi, f_hi, g_hi, hh_hi]
		var vals_lo := [a_lo, b_lo, c_lo, d_lo, e_lo, f_lo, g_lo, hh_lo]
		for i in 8:
			var sum_l := h_lo[i] + int(vals_lo[i])
			h_lo[i] = sum_l & 0xFFFFFFFF
			h_hi[i] = (h_hi[i] + int(vals_hi[i]) + (sum_l >> 32)) & 0xFFFFFFFF

	var out := PackedByteArray()
	out.resize(64)
	for i in 8:
		var hi := h_hi[i]
		var lo := h_lo[i]
		var off := i * 8
		out[off] = (hi >> 24) & 0xFF
		out[off + 1] = (hi >> 16) & 0xFF
		out[off + 2] = (hi >> 8) & 0xFF
		out[off + 3] = hi & 0xFF
		out[off + 4] = (lo >> 24) & 0xFF
		out[off + 5] = (lo >> 16) & 0xFF
		out[off + 6] = (lo >> 8) & 0xFF
		out[off + 7] = lo & 0xFF
	return out


static func compute_experiment_bucket(experiment_id: String, installation_id: String) -> float:
	var seed_str := "%s:%s" % [experiment_id, installation_id]
	var digest := sha256(seed_str.to_utf8_buffer())
	if digest.size() < 4:
		return 0.0
	var uint32 := ((int(digest[0]) & 0xFF) << 24) | ((int(digest[1]) & 0xFF) << 16) | ((int(digest[2]) & 0xFF) << 8) | (int(digest[3]) & 0xFF)
	return floor(((float(uint32) / 4294967296.0) * 100.0) * 100.0) / 100.0


static func generate_uuid_v4() -> String:
	var c := Crypto.new()
	var b := c.generate_random_bytes(16)
	if b.size() != 16:
		b.resize(16)
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		for i in 16:
			b[i] = rng.randi_range(0, 255)
	b[6] = (b[6] & 0x0F) | 0x40
	b[8] = (b[8] & 0x3F) | 0x80
	var hex := b.hex_encode()
	return "%s-%s-%s-%s-%s" % [hex.substr(0, 8), hex.substr(8, 4), hex.substr(12, 4), hex.substr(16, 4), hex.substr(20, 12)]


# --- RFC 8032 Ed25519 verification --------------------------------------------------

static func verify(sig_bytes: PackedByteArray, msg_bytes: PackedByteArray, pub_key_bytes: PackedByteArray) -> bool:
	if sig_bytes.size() != 64 or pub_key_bytes.size() != 32:
		return false

	# Reject non-canonical scalar S >= L (RFC 8032 Section 5.1.7).
	if not _scalar_lt_l(sig_bytes, 32):
		return false

	# Unpack public key A and signature commitment R (both enforce canonical y < p and on-curve).
	var a_pt := _new_point()
	if not _unpack_point(a_pt, pub_key_bytes, 0):
		return false
	var r_pt := _new_point()
	if not _unpack_point(r_pt, sig_bytes, 0):
		return false

	# Negate A -> -A = (-X, Y, Z, -T) for verifying [S]B + [k](-A) == R.
	var neg_a := _new_point()
	_gf_sub(neg_a[0], _GF0, a_pt[0])
	_gf_set(neg_a[1], a_pt[1])
	_gf_set(neg_a[2], a_pt[2])
	_gf_sub(neg_a[3], _GF0, a_pt[3])

	# Compute h = SHA-512(R || A || M) mod L.
	var hash_input := PackedByteArray()
	hash_input.resize(64 + msg_bytes.size())
	for i in 32:
		hash_input[i] = sig_bytes[i]
		hash_input[32 + i] = pub_key_bytes[i]
	for i in msg_bytes.size():
		hash_input[64 + i] = msg_bytes[i]
	var h_digest := sha512(hash_input)
	var k := _mod_l(h_digest)

	# Compute P = [S]B + [k](-A) and verify pack(P) == R_bytes.
	var p := _new_point()
	_scalarmult(p, neg_a, k)
	var q := _new_point()
	_scalarbase(q, sig_bytes, 32)
	_point_add(p, q)

	var check_r := _pack_point(p)
	var diff := 0
	for i in 32:
		diff |= int(check_r[i]) ^ int(sig_bytes[i])
	return diff == 0


static func _scalar_lt_l(bytes: PackedByteArray, offset: int) -> bool:
	for i in range(31, -1, -1):
		var b := int(bytes[offset + i]) & 0xFF
		var li := _L[i]
		if b < li:
			return true
		if b > li:
			return false
	return false


static func _is_canonical_y(bytes: PackedByteArray, offset: int) -> bool:
	# p = 2^255 - 19: little-endian [0xed, 0xff, ..., 0xff, 0x7f]
	var top := int(bytes[offset + 31]) & 0x7F
	if top < 0x7F:
		return true
	for i in range(30, 0, -1):
		if (int(bytes[offset + i]) & 0xFF) < 0xFF:
			return true
	return (int(bytes[offset]) & 0xFF) < 0xED


static func _new_gf() -> Array[int]:
	var r: Array[int] = []
	r.resize(16)
	r.fill(0)
	return r


static func _new_point() -> Array:
	return [_new_gf(), _new_gf(), _new_gf(), _new_gf()]


static func _gf_set(o: Array[int], a: Array[int]) -> void:
	for i in 16:
		o[i] = a[i]


static func _gf_add(o: Array[int], a: Array[int], b: Array[int]) -> void:
	for i in 16:
		o[i] = a[i] + b[i]


static func _gf_sub(o: Array[int], a: Array[int], b: Array[int]) -> void:
	for i in 16:
		o[i] = a[i] - b[i]


static func _gf_car(o: Array[int]) -> void:
	for i in 16:
		o[i] += 65536
		var c: int = o[i] >> 16
		var next_idx := (i + 1) if i < 15 else 0
		o[next_idx] += c - 1 + (37 * (c - 1) if i == 15 else 0)
		o[i] -= c << 16


static func _gf_sel(p: Array[int], q: Array[int], b: int) -> void:
	var c := ~(b - 1)
	for i in 16:
		var t := c & (p[i] ^ q[i])
		p[i] ^= t
		q[i] ^= t


static func _gf_cswap(p: Array, q: Array, b: int) -> void:
	for i in 4:
		_gf_sel(p[i], q[i], b)


static func _gf_mul(o: Array[int], a: Array[int], b: Array[int]) -> void:
	var t: Array[int] = []
	t.resize(31)
	t.fill(0)
	for i in 16:
		var ai := a[i]
		for j in 16:
			t[i + j] += ai * b[j]
	for i in 15:
		t[i] += 38 * t[i + 16]
	for i in 16:
		o[i] = t[i]
	_gf_car(o)
	_gf_car(o)


static func _gf_sq(o: Array[int], a: Array[int]) -> void:
	_gf_mul(o, a, a)


static func _gf_pack(a: Array[int]) -> PackedByteArray:
	var t := _new_gf()
	var m := _new_gf()
	_gf_set(t, a)
	_gf_car(t)
	_gf_car(t)
	_gf_car(t)
	for _j in 2:
		m[0] = t[0] - 0xFFED
		for i in range(1, 15):
			m[i] = t[i] - 0xFFFF - ((m[i - 1] >> 16) & 1)
			m[i - 1] &= 0xFFFF
		m[15] = t[15] - 0x7FFF - ((m[14] >> 16) & 1)
		var b := (m[15] >> 16) & 1
		m[14] &= 0xFFFF
		_gf_sel(t, m, 1 - b)
	var out := PackedByteArray()
	out.resize(32)
	for i in 16:
		out[2 * i] = t[i] & 0xFF
		out[2 * i + 1] = (t[i] >> 8) & 0xFF
	return out


static func _gf_unpack(o: Array[int], bytes: PackedByteArray, offset: int) -> void:
	for i in 16:
		o[i] = (int(bytes[offset + 2 * i]) & 0xFF) + ((int(bytes[offset + 2 * i + 1]) & 0xFF) << 8)
	o[15] &= 0x7FFF


static func _gf_neq(a: Array[int], b: Array[int]) -> int:
	var c := _gf_pack(a)
	var d := _gf_pack(b)
	var r := 0
	for i in 32:
		r |= int(c[i]) ^ int(d[i])
	return 1 if r != 0 else 0


static func _gf_par(a: Array[int]) -> int:
	var d := _gf_pack(a)
	return int(d[0]) & 1


static func _gf_pow2523(o: Array[int], a: Array[int]) -> void:
	var c := _new_gf()
	_gf_set(c, a)
	for i in range(250, -1, -1):
		_gf_sq(c, c)
		if i != 1:
			_gf_mul(c, c, a)
	_gf_set(o, c)


static func _gf_inv(o: Array[int], a: Array[int]) -> void:
	var c := _new_gf()
	_gf_set(c, a)
	for i in range(253, -1, -1):
		_gf_sq(c, c)
		if i != 2 and i != 4:
			_gf_mul(c, c, a)
	_gf_set(o, c)


static func _unpack_point(r: Array, bytes: PackedByteArray, offset: int) -> bool:
	if not _is_canonical_y(bytes, offset):
		return false
	var t := _new_gf()
	var chk := _new_gf()
	var num := _new_gf()
	var den := _new_gf()
	_gf_set(r[2], _GF1)
	_gf_unpack(r[1], bytes, offset)
	_gf_sq(num, r[1])
	_gf_mul(den, num, _D)
	_gf_sub(num, num, r[2])
	_gf_add(den, r[2], den)

	_gf_mul(t, den, den)
	_gf_mul(t, t, den)
	_gf_mul(r[0], t, num)
	_gf_mul(t, t, t)
	_gf_mul(t, t, den)
	_gf_mul(t, t, num)
	_gf_pow2523(t, t)
	_gf_mul(r[0], r[0], t)

	_gf_sq(chk, r[0])
	_gf_mul(chk, chk, den)
	if _gf_neq(chk, num) != 0:
		_gf_mul(r[0], r[0], _I)
	_gf_sq(chk, r[0])
	_gf_mul(chk, chk, den)
	if _gf_neq(chk, num) != 0:
		return false

	var sign_bit := (int(bytes[offset + 31]) >> 7) & 1
	var x_bytes := _gf_pack(r[0])
	var x_is_zero := true
	for i in 32:
		if x_bytes[i] != 0:
			x_is_zero = false
			break
	if x_is_zero and sign_bit == 1:
		return false
	if (int(x_bytes[0]) & 1) != sign_bit:
		_gf_sub(r[0], _GF0, r[0])
	_gf_mul(r[3], r[0], r[1])
	return true


static func _pack_point(p: Array) -> PackedByteArray:
	var tx := _new_gf()
	var ty := _new_gf()
	var zi := _new_gf()
	_gf_inv(zi, p[2])
	_gf_mul(tx, p[0], zi)
	_gf_mul(ty, p[1], zi)
	var out := _gf_pack(ty)
	out[31] ^= _gf_par(tx) << 7
	return out


static func _point_add(p: Array, q: Array) -> void:
	var a := _new_gf()
	var b := _new_gf()
	var c := _new_gf()
	var d := _new_gf()
	var e := _new_gf()
	var f := _new_gf()
	var g := _new_gf()
	var h := _new_gf()
	var t := _new_gf()

	_gf_sub(a, p[1], p[0])
	_gf_sub(t, q[1], q[0])
	_gf_mul(a, a, t)
	_gf_add(b, p[0], p[1])
	_gf_add(t, q[0], q[1])
	_gf_mul(b, b, t)
	_gf_mul(c, p[3], q[3])
	_gf_mul(c, c, _D2)
	_gf_mul(d, p[2], q[2])
	_gf_add(d, d, d)
	_gf_sub(e, b, a)
	_gf_sub(f, d, c)
	_gf_add(g, d, c)
	_gf_add(h, b, a)

	_gf_mul(p[0], e, f)
	_gf_mul(p[1], h, g)
	_gf_mul(p[2], g, f)
	_gf_mul(p[3], e, h)


static func _scalarmult(p: Array, q: Array, s: PackedByteArray, s_offset: int = 0) -> void:
	_gf_set(p[0], _GF0)
	_gf_set(p[1], _GF1)
	_gf_set(p[2], _GF1)
	_gf_set(p[3], _GF0)
	var q_copy := _new_point()
	for idx in 4:
		_gf_set(q_copy[idx], q[idx])
	for i in range(255, -1, -1):
		var b := (int(s[s_offset + (i >> 3)]) >> (i & 7)) & 1
		_gf_cswap(p, q_copy, b)
		_point_add(q_copy, p)
		_point_add(p, p)
		_gf_cswap(p, q_copy, b)


static func _scalarbase(p: Array, s: PackedByteArray, s_offset: int = 0) -> void:
	var q := _new_point()
	_gf_set(q[0], _BX)
	_gf_set(q[1], _BY)
	_gf_set(q[2], _GF1)
	_gf_mul(q[3], _BX, _BY)
	_scalarmult(p, q, s, s_offset)


static func _mod_l(h_digest: PackedByteArray) -> PackedByteArray:
	var x: Array[int] = []
	x.resize(64)
	for i in 64:
		x[i] = int(h_digest[i]) & 0xFF
	for i in range(63, 31, -1):
		var carry := 0
		var xi := x[i]
		var j := i - 32
		var k_end := i - 12
		while j < k_end:
			x[j] += carry - 16 * xi * _L[j - (i - 32)]
			carry = (x[j] + 128) >> 8
			x[j] -= carry * 256
			j += 1
		x[j] += carry
		x[i] = 0
	var carry := 0
	for j in 32:
		x[j] += carry - (x[31] >> 4) * _L[j]
		carry = x[j] >> 8
		x[j] &= 255
	for j in 32:
		x[j] -= carry * _L[j]
	for i in 32:
		x[i + 1] += x[i] >> 8
		x[i] &= 255
	var out := PackedByteArray()
	out.resize(32)
	for i in 32:
		out[i] = x[i] & 0xFF
	return out

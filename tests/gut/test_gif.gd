extends GutTest

## GIFエンコーダのテスト。ヘッダ・ループ拡張・トレーラーと、
## 大きめのノイズ画像でも壊れないこと（LZWコードサイズ成長）を確認する。


func _make_frame(width: int, height: int, seed_value: int) -> Image:
	var img := Image.create(width, height, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for y in range(height):
		for x in range(width):
			img.set_pixel(x, y, Color(rng.randf(), rng.randf(), rng.randf()))
	return img


func test_gif_header_and_trailer() -> void:
	var frames := [_make_frame(16, 16, 1), _make_frame(16, 16, 2)]
	var bytes := GifEncoder.encode(frames, 10, true)
	assert_gt(bytes.size(), 100)
	assert_eq(bytes.slice(0, 6).get_string_from_ascii(), "GIF89a")
	assert_eq(bytes[bytes.size() - 1], 0x3B)
	assert_true(_contains(bytes, "NETSCAPE2.0".to_ascii_buffer()))


func test_gif_no_loop_and_empty() -> void:
	var bytes := GifEncoder.encode([_make_frame(8, 8, 3)], 5, false)
	assert_false(_contains(bytes, "NETSCAPE2.0".to_ascii_buffer()))
	assert_eq(GifEncoder.encode([], 10, true).size(), 0)


func test_gif_large_noise_frame() -> void:
	var bytes := GifEncoder.encode([_make_frame(120, 90, 42)], 10, true)
	assert_eq(bytes.slice(0, 6).get_string_from_ascii(), "GIF89a")
	assert_eq(bytes[bytes.size() - 1], 0x3B)


func _contains(haystack: PackedByteArray, needle: PackedByteArray) -> bool:
	for i in range(haystack.size() - needle.size() + 1):
		if haystack.slice(i, i + needle.size()) == needle:
			return true
	return false

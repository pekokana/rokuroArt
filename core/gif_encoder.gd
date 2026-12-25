class_name GifEncoder
extends RefCounted

## アニメーションGIF（GIF89a）エンコーダ。純GDScript実装。
## note等への掲載用に、アプリ内で直接GIFを書き出すため（2026-12-25本人要望）。
## 色は 3-3-2 のカラーキューブ256色へ量子化する（高速・決定的）。
## 連番PNG書き出しは従来どおり残す。


## frames: 同じ大きさの Image 配列。delay_cs: 1フレームの表示時間（1/100秒）。
## loop: true で無限ループ（NETSCAPE2.0拡張）。
static func encode(frames: Array, delay_cs: int = 10, loop: bool = true) -> PackedByteArray:
	var out := PackedByteArray()
	if frames.is_empty():
		return out
	var width: int = frames[0].get_width()
	var height: int = frames[0].get_height()
	out.append_array("GIF89a".to_ascii_buffer())
	_append_u16(out, width)
	_append_u16(out, height)
	out.append(0xF7)  # 全体カラーテーブルあり・256色
	out.append(0)  # 背景色インデックス
	out.append(0)  # アスペクト比
	for i in range(256):
		out.append(((i >> 5) & 7) * 255 / 7)
		out.append(((i >> 2) & 7) * 255 / 7)
		out.append((i & 3) * 255 / 3)
	if loop:
		out.append_array(PackedByteArray([
			0x21, 0xFF, 0x0B]))
		out.append_array("NETSCAPE2.0".to_ascii_buffer())
		out.append_array(PackedByteArray([3, 1, 0, 0, 0]))
	for frame in frames:
		# Graphic Control Extension（遅延時間）
		out.append_array(PackedByteArray([0x21, 0xF9, 4, 0]))
		_append_u16(out, delay_cs)
		out.append_array(PackedByteArray([0, 0]))
		# Image Descriptor
		out.append(0x2C)
		_append_u16(out, 0)
		_append_u16(out, 0)
		_append_u16(out, width)
		_append_u16(out, height)
		out.append(0)
		out.append(8)  # LZW最小コードサイズ
		var indices := _quantize(frame)
		var compressed := GifEncoder.new()._lzw(indices, 8)
		var pos := 0
		while pos < compressed.size():
			var chunk := mini(255, compressed.size() - pos)
			out.append(chunk)
			out.append_array(compressed.slice(pos, pos + chunk))
			pos += chunk
		out.append(0)
	out.append(0x3B)  # トレーラー
	return out


static func _append_u16(out: PackedByteArray, value: int) -> void:
	out.append(value & 0xFF)
	out.append((value >> 8) & 0xFF)


static func _quantize(image: Image) -> PackedByteArray:
	var img := image
	if img.get_format() != Image.FORMAT_RGB8:
		img = img.duplicate()
		img.convert(Image.FORMAT_RGB8)
	var data := img.get_data()
	var indices := PackedByteArray()
	indices.resize(img.get_width() * img.get_height())
	for i in range(indices.size()):
		var r := data[i * 3]
		var g := data[i * 3 + 1]
		var b := data[i * 3 + 2]
		indices[i] = ((r >> 5) << 5) | ((g >> 5) << 2) | (b >> 6)
	return indices


## GIF用LZW圧縮。コードサイズは辞書の成長に合わせて増やす。
var _bit_buffer := 0
var _bit_count := 0
var _code_size := 9
var _out := PackedByteArray()


func _emit(code: int) -> void:
	_bit_buffer |= code << _bit_count
	_bit_count += _code_size
	while _bit_count >= 8:
		_out.append(_bit_buffer & 0xFF)
		_bit_buffer >>= 8
		_bit_count -= 8


func _lzw(indices: PackedByteArray, min_code_size: int) -> PackedByteArray:
	var clear_code := 1 << min_code_size
	var end_code := clear_code + 1
	_out = PackedByteArray()
	_bit_buffer = 0
	_bit_count = 0
	_code_size = min_code_size + 1
	var next_code := end_code + 1
	var dictionary := {}
	_emit(clear_code)
	if indices.is_empty():
		_emit(end_code)
	else:
		var prefix := PackedByteArray([indices[0]])
		for i in range(1, indices.size()):
			var candidate := prefix.duplicate()
			candidate.append(indices[i])
			var key := candidate.hex_encode()
			if dictionary.has(key):
				prefix = candidate
			else:
				_emit(_code_of(prefix, dictionary, clear_code))
				if next_code < 4096:
					dictionary[key] = next_code
					next_code += 1
					if next_code > (1 << _code_size) and _code_size < 12:
						_code_size += 1
				else:
					_emit(clear_code)
					dictionary.clear()
					next_code = end_code + 1
					_code_size = min_code_size + 1
				prefix = PackedByteArray([indices[i]])
		_emit(_code_of(prefix, dictionary, clear_code))
		_emit(end_code)
	if _bit_count > 0:
		_out.append(_bit_buffer & 0xFF)
	return _out


static func _code_of(prefix: PackedByteArray, dictionary: Dictionary,
		clear_code: int) -> int:
	if prefix.size() == 1:
		return prefix[0]
	return int(dictionary[prefix.hex_encode()])

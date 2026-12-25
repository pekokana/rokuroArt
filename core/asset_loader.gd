class_name AssetLoader
extends RefCounted

## パック内アセット（バイト列）からテクスチャ/音声ストリームを作る。


static func texture_from_bytes(bytes: PackedByteArray, name: String) -> Texture2D:
	var image := Image.new()
	var ext := name.get_extension().to_lower()
	var err := ERR_FILE_UNRECOGNIZED
	match ext:
		"png":
			err = image.load_png_from_buffer(bytes)
		"jpg", "jpeg":
			err = image.load_jpg_from_buffer(bytes)
		"webp":
			err = image.load_webp_from_buffer(bytes)
	if err != OK:
		return null
	return ImageTexture.create_from_image(image)


static func audio_from_bytes(bytes: PackedByteArray, name: String) -> AudioStream:
	var ext := name.get_extension().to_lower()
	match ext:
		"mp3":
			var stream := AudioStreamMP3.new()
			stream.data = bytes
			return stream
		"ogg":
			return AudioStreamOggVorbis.load_from_buffer(bytes)
	return null

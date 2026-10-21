class_name SoundEffect
extends Resource
## One game sound: a few interchangeable recordings (a random one plays each time)
## with its loudness, a small random pitch/volume variation and a limit on how
## many copies may play at once. Played through BattleAudio.

## Variations; one is picked at random each time.
@export var streams: Array[AudioStream] = []
@export_range(-40.0, 12.0, 0.1, "suffix:dB") var volume_db := 0.0
## Random +/- volume change per play, to avoid mechanical repetition.
@export_range(0.0, 6.0, 0.1, "suffix:dB") var volume_jitter_db := 1.0
@export_range(0.5, 2.0, 0.01) var pitch_min := 0.97
@export_range(0.5, 2.0, 0.01) var pitch_max := 1.03
## Most copies of this sound playing at the same moment; extra plays are skipped.
@export_range(1, 32) var max_instances := 6
## Distance (world pixels) at which the sound fades out completely.
@export_range(100.0, 10000.0, 10.0, "suffix:px") var max_distance := 3000.0


func pick_stream() -> AudioStream:
	if streams.is_empty():
		return null
	return streams[randi() % streams.size()]

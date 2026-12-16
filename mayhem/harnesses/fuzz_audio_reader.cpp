// Uploaded audio (WAV/FLAC/MP3/Ogg Vorbis/Opus/Matroska) -> AudioReader, the
// path /v1/audio/transcriptions takes for request bodies.
#include <cstdint>
#include <cstddef>
#include "audio/audio_reader.hpp"
extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size) {
  AudioReader reader;
  audio_data_t audio;
  reader.load_audio_from_memory(data, size, audio, 16000, MonoDownmixMode::MEAN);
  return 0;
}

// Image preprocessing: bicubic antialias resize + rescale/normalize on planar RGB.
#include <cstdint>
#include <cstddef>
#include <vector>
#include "image_process_utils/imageproc.hpp"
extern "C" int LLVMFuzzerTestOneInput(const uint8_t* d, size_t n) {
  if (n < 5) return -1;
  int sw = 1 + d[0] % 128, sh = 1 + d[1] % 128, dw = 1 + d[2] % 128, dh = 1 + d[3] % 128;
  bool aa = d[4] & 1;
  std::vector<uint8_t> px(static_cast<size_t>(3) * sw * sh, 0);
  for (size_t i = 5, j = 0; i < n && j < px.size(); ++i, ++j) px[j] = d[i];
  auto a = imgproc::resize_bicubic_antialias_rgb_planar(px.data(), sw, sh, dw, dh, aa);
  auto b = imgproc::resize_bicubic_antialias_rgb_planar_optimized(px.data(), sw, sh, dw, dh, aa);
  std::vector<float> out(static_cast<size_t>(3) * dw * dh);
  if (a.size() >= out.size())
    imgproc::rescale_and_normalize(a.data(), out.data(), dw, dh, 3, true, 1.0f / 255, true, 0.5f, 0.5f);
  return 0;
}

#pragma once
#include <stdint.h>

/// The little of ONNX Runtime that the Sinhala model needs. Every function that can fail returns a message to free, or NULL.
char *_Nullable ort_open(const char *_Nonnull path, int threads, void *_Nullable *_Nonnull session);
/// Runs the model on [1, 1, count] samples. `scores` is [frames, width], to be freed.
char *_Nullable ort_run(void *_Nonnull session, const float *_Nonnull samples, int64_t count,
                        float *_Nullable *_Nonnull scores, int64_t *_Nonnull frames, int64_t *_Nonnull width);
void ort_close(void *_Nonnull session);

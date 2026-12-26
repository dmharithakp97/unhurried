#include "OrtBridge.h"
#include <onnxruntime/onnxruntime_c_api.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    OrtEnv *env;
    OrtSession *session;
    OrtMemoryInfo *memory;
    char *input;
    char *output;
} Session;

static const OrtApi *api(void) { return OrtGetApiBase()->GetApi(ORT_API_VERSION); }

static char *problem(OrtStatus *status) {
    if (!status) return NULL;
    char *message = strdup(api()->GetErrorMessage(status));
    api()->ReleaseStatus(status);
    return message;
}

char *ort_open(const char *path, int threads, void **session) {
    const OrtApi *ort = api();
    if (!ort) return strdup("This ONNX Runtime is too old.");
    Session *s = calloc(1, sizeof(Session));
    OrtSessionOptions *options = NULL;
    OrtAllocator *allocator = NULL;
    char *failed = problem(ort->CreateEnv(ORT_LOGGING_LEVEL_WARNING, "unhurried", &s->env));
    if (!failed) failed = problem(ort->CreateSessionOptions(&options));
    if (!failed) failed = problem(ort->SetIntraOpNumThreads(options, threads));
    if (!failed) failed = problem(ort->CreateSession(s->env, path, options, &s->session));
    if (!failed) failed = problem(ort->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &s->memory));
    if (!failed) failed = problem(ort->GetAllocatorWithDefaultOptions(&allocator));
    if (!failed) failed = problem(ort->SessionGetInputName(s->session, 0, allocator, &s->input));
    if (!failed) failed = problem(ort->SessionGetOutputName(s->session, 0, allocator, &s->output));
    if (options) ort->ReleaseSessionOptions(options);
    if (failed) {
        ort_close(s);
        return failed;
    }
    *session = s;
    return NULL;
}

char *ort_run(void *session, const float *samples, int64_t count, float **scores, int64_t *frames, int64_t *width) {
    const OrtApi *ort = api();
    Session *s = session;
    const int64_t shape[3] = {1, 1, count};
    OrtValue *input = NULL;
    OrtValue *output = NULL;
    OrtTensorTypeAndShapeInfo *info = NULL;
    int64_t size[3] = {0, 0, 0};
    float *values = NULL;
    char *failed = problem(ort->CreateTensorWithDataAsOrtValue(s->memory, (void *)samples, (size_t)count * sizeof(float), shape, 3,
                                                               ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &input));
    const char *inputs[1] = {s->input};
    const char *outputs[1] = {s->output};
    if (!failed) failed = problem(ort->Run(s->session, NULL, inputs, (const OrtValue *const *)&input, 1, outputs, 1, &output));
    if (!failed) failed = problem(ort->GetTensorTypeAndShape(output, &info));
    if (!failed) failed = problem(ort->GetDimensions(info, size, 3));
    if (!failed) failed = problem(ort->GetTensorMutableData(output, (void **)&values));
    if (!failed) {
        size_t bytes = (size_t)(size[1] * size[2]) * sizeof(float);
        *scores = malloc(bytes);
        memcpy(*scores, values, bytes);
        *frames = size[1];
        *width = size[2];
    }
    if (info) ort->ReleaseTensorTypeAndShapeInfo(info);
    if (output) ort->ReleaseValue(output);
    if (input) ort->ReleaseValue(input);
    return failed;
}

void ort_close(void *session) {
    const OrtApi *ort = api();
    Session *s = session;
    if (s->memory) ort->ReleaseMemoryInfo(s->memory);
    if (s->session) ort->ReleaseSession(s->session);
    if (s->env) ort->ReleaseEnv(s->env);
    free(s);
}

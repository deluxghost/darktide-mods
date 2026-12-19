#pragma once
#include <stdint.h>

#define GOOD_OLD_OUTLINES_API __declspec(dllexport)

#ifdef __cplusplus
extern "C" {
#endif

// All exports run on the game's Lua thread, with no concurrent lifecycle calls.
// Error buffers belong to the caller. 1 means success, 0 means failure.
// GetConfig returns a native-owned snapshot, never the engine's writable address.
// The snapshot remains valid until the next successful GetConfig call.
GOOD_OLD_OUTLINES_API const void *GoodOldOutlines_GetConfig(uint32_t *size, char *error,
                                                            int capacity);
GOOD_OLD_OUTLINES_API int GoodOldOutlines_ApplyConfig(const void *data, uint32_t size, char *error,
                                                      int capacity);
GOOD_OLD_OUTLINES_API int GoodOldOutlines_RestoreConfig(char *error, int capacity);

// The caller must synchronize the renderer before changing config or removing hooks.
// ApplyConfig/RestoreConfig rebuild only render graph layers, generators and viewport templates.
GOOD_OLD_OUTLINES_API int GoodOldOutlines_Start(const char *shader_directory, char *error,
                                                int capacity);
GOOD_OLD_OUTLINES_API int GoodOldOutlines_SetEnabled(int enabled);
// Called with drawing disabled and the renderer synchronized after ApplyConfig.
// The returned bindless UAV index is passed through each outline material's unused parameter.
GOOD_OLD_OUTLINES_API int GoodOldOutlines_ConfigureLayers(int enabled, uint32_t *binding,
                                                        char *error, int capacity);
// GetError returns null until a render-thread failure occurs. The first error is retained;
// its native-owned text is immutable and valid until process exit.
GOOD_OLD_OUTLINES_API const char *GoodOldOutlines_GetError(void);
// PollWarning copies and removes one nonfatal program failure: 1 message, 0 empty,
// -1 insufficient capacity (message retained). No render-thread callback enters Lua.
GOOD_OLD_OUTLINES_API int GoodOldOutlines_PollWarning(char *message, int capacity);
// PollLayerOverflow consumes the first capacity overflow per layered readback start:
// 0 means no event, otherwise shared-pool requests (including failed allocations).
GOOD_OLD_OUTLINES_API uint32_t GoodOldOutlines_PollLayerOverflow(void);
GOOD_OLD_OUTLINES_API int GoodOldOutlines_Remove(char *error, int capacity);

#ifdef __cplusplus
}
#endif

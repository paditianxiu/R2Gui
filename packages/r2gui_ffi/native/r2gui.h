#ifndef R2GUI_H
#define R2GUI_H

#include <stddef.h>
#include <stdint.h>

#if defined(__GNUC__) || defined(__clang__)
#define R2GUI_API __attribute__((visibility("default")))
#else
#define R2GUI_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* Status codes use int32_t across the ABI. Keep existing values stable. */
enum r2gui_status {
    R2GUI_OK = 0,
    R2GUI_INVALID_ARGUMENT = 1,
    R2GUI_OPEN_FAILED = 2,
    R2GUI_CORE_FAILED = 3,
    R2GUI_LOAD_FAILED = 4,
    R2GUI_COMMAND_FAILED = 5,
    R2GUI_DECOMPILER_FAILED = 6
};

/* Borrowed, immutable strings with process lifetime. */
R2GUI_API const char *r2gui_version(void);
R2GUI_API const char *r2gui_status_message(int32_t status);

/*
 * Open a local regular file read-only and run an ordered batch of trusted
 * radare2 text commands in one RCore. Path and commands are NUL-terminated.
 * Commands can change core state and have process side effects. Do not pass
 * user-supplied command text to this API.
 *
 * For a nonzero count, commands and outputs each point to count entries.
 * The two arrays must not overlap. On success the caller takes ownership of
 * each output string and releases it with r2gui_buffer_free. On failure every
 * writable output slot is set to NULL and failed_command, when present, is
 * set to the failed zero-based command index or SIZE_MAX for other failures.
 * A zero count validates the file without executing a command.
 *
 * Calls are synchronous and serialized inside the library. Use a worker
 * thread or isolate for calls from a GUI.
 */
R2GUI_API int32_t r2gui_run_file(const char *path, const char *const *commands,
    size_t count, char **outputs, size_t *failed_command);

/* Use an application-writable temporary parent for bundled Sleigh files.
 * NULL selects the system temporary path. The bridge removes its private
 * subdirectory before returning. */
R2GUI_API int32_t r2gui_run_file_with_tmpdir(const char *path,
    const char *const *commands, size_t count, char **outputs,
    size_t *failed_command, const char *tmpdir);

/* Free a string returned by r2gui_run_file. NULL is accepted. */
R2GUI_API void r2gui_buffer_free(char *buffer);

#ifdef __cplusplus
}
#endif

#endif

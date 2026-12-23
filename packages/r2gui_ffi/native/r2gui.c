#include "r2gui.h"

#include <pthread.h>
#include <stdlib.h>
#include <sys/stat.h>

#include <r_core.h>
#include <r_version.h>

#include "r2gui_sleigh_data.h"

extern RCorePlugin r_core_plugin_r2ghidra;

/* radare2 has process-wide state in addition to its per-core console. Keep
 * each core's entire lifetime on one thread and serialize calls from isolates. */
static pthread_mutex_t core_mutex = PTHREAD_MUTEX_INITIALIZER;

/* r2ghidra reads its specifications by path. Give it a fresh private directory
 * containing only the verified, bundled files for the lifetime of this core. */
static char *open_sleigh(const char *tmpdir) {
    char *fallback = tmpdir ? NULL : r_file_tmpdir();
    const char *base = tmpdir ? tmpdir : fallback;
    char *directory = base ? r_str_newf("%s/r2gui-sleigh-XXXXXX", base) : NULL;
    free(fallback);
    if (!directory || !mkdtemp(directory)) {
        free(directory);
        return NULL;
    }
    for (size_t i = 0; i < R_ARRAY_SIZE(r2gui_sleigh_files); i++) {
        char *path = r_file_new(directory, r2gui_sleigh_files[i].name, NULL);
        const bool written = path && r_file_dump(path,
            r2gui_sleigh_blob + r2gui_sleigh_files[i].offset,
            r2gui_sleigh_files[i].size, false);
        free(path);
        if (!written) {
            r_file_rm_rf(directory);
            free(directory);
            return NULL;
        }
    }
    return directory;
}

const char *r2gui_version(void) {
    return R2_VERSION;
}

const char *r2gui_status_message(int32_t status) {
    switch (status) {
    case R2GUI_OK: return "Success";
    case R2GUI_INVALID_ARGUMENT: return "Invalid file path or command batch";
    case R2GUI_OPEN_FAILED: return "Cannot open a readable local file";
    case R2GUI_CORE_FAILED: return "Cannot initialize the radare2 core";
    case R2GUI_LOAD_FAILED: return "Cannot load the file in radare2";
    case R2GUI_COMMAND_FAILED: return "radare2 command failed";
    case R2GUI_DECOMPILER_FAILED: return "Cannot initialize the bundled r2ghidra decompiler";
    default: return "Unknown radare2 bridge status";
    }
}

int32_t r2gui_run_file(const char *path, const char *const *commands,
    size_t count, char **outputs, size_t *failed_command) {
    return r2gui_run_file_with_tmpdir(path, commands, count, outputs,
        failed_command, NULL);
}

int32_t r2gui_run_file_with_tmpdir(const char *path, const char *const *commands,
    size_t count, char **outputs, size_t *failed_command, const char *tmpdir) {
    if (failed_command) {
        *failed_command = SIZE_MAX;
    }
    if (outputs) {
        for (size_t i = 0; i < count; i++) {
            outputs[i] = NULL;
        }
    }
    if (!path || !*path || (count && (!commands || !outputs))) {
        return R2GUI_INVALID_ARGUMENT;
    }
    for (size_t i = 0; i < count; i++) {
        if (!commands[i] || !*commands[i]) {
            if (failed_command) {
                *failed_command = i;
            }
            return R2GUI_INVALID_ARGUMENT;
        }
    }

    /* Canonicalize the path before giving it to radare2's I/O dispatcher. */
    char *local_path = realpath(path, NULL);
    struct stat info;
    if (!local_path || stat(local_path, &info) != 0 || !S_ISREG(info.st_mode)) {
        free(local_path);
        return R2GUI_OPEN_FAILED;
    }
    if (pthread_mutex_lock(&core_mutex) != 0) {
        free(local_path);
        return R2GUI_CORE_FAILED;
    }

    int32_t status = R2GUI_CORE_FAILED;
    char *sleigh = NULL;
    r_sys_signable(false);
    RCore *core = r_core_new();
    if (core) {
        r_cons_set_embedded(core->cons, true);
        r_config_set_b(core->config, "scr.interactive", false);
        r_config_set_i(core->config, "scr.color", 0);
        status = R2GUI_OPEN_FAILED;
        if (r_core_file_open(core, local_path, R_PERM_R, 0)) {
            status = R2GUI_LOAD_FAILED;
            if (r_core_bin_load(core, local_path, UT64_MAX)) {
                status = R2GUI_OK;
                for (size_t i = 0; i < count; i++) {
                    if (!sleigh && (r_str_startswith(commands[i], "pdg") ||
                            r_str_startswith(commands[i], "pd:g"))) {
                        sleigh = open_sleigh(tmpdir);
                        if (!sleigh || !r_core_plugin_add(core->rcmd, &r_core_plugin_r2ghidra) ||
                            !r_config_set(core->config, "r2ghidra.sleighhome", sleigh)) {
                            if (failed_command) {
                                *failed_command = i;
                            }
                            status = R2GUI_DECOMPILER_FAILED;
                            break;
                        }
                    }
                    outputs[i] = r_core_cmd_str(core, commands[i]);
                    if (!outputs[i]) {
                        if (failed_command) {
                            *failed_command = i;
                        }
                        status = R2GUI_COMMAND_FAILED;
                        break;
                    }
                }
            }
        }
        r_core_free(core);
    }
    if (sleigh) {
        r_file_rm_rf(sleigh);
        free(sleigh);
    }
    pthread_mutex_unlock(&core_mutex);
    free(local_path);

    if (status != R2GUI_OK && outputs) {
        for (size_t i = 0; i < count; i++) {
            r2gui_buffer_free(outputs[i]);
            outputs[i] = NULL;
        }
    }
    return status;
}

void r2gui_buffer_free(char *buffer) {
    free(buffer);
}

#include "r2gui.h"

#include <stdio.h>
#include <string.h>

/* CTest invokes this executable with the expected version. Use the executable
 * itself as the ELF fixture so the smoke test also checks the built-in loader. */
int main(int argc, char **argv) {
    if (argc != 2 || strcmp(r2gui_version(), argv[1]) != 0) {
        fprintf(stderr, "Unexpected radare2 version: %s\n", r2gui_version());
        return 1;
    }

    const char *commands[] = {"ij", "s 0x10", "s"};
    char *outputs[3];
    size_t failed_command;
    int32_t status = r2gui_run_file(argv[0], commands, 3, outputs, &failed_command);
    if (status != R2GUI_OK) {
        fprintf(stderr, "%s (command index %zu)\n", r2gui_status_message(status), failed_command);
        return 1;
    }
    const int valid = strstr(outputs[0], "elf") && strstr(outputs[2], "0x10");
    for (size_t i = 0; i < 3; i++) {
        r2gui_buffer_free(outputs[i]);
    }
    if (!valid) {
        fputs("Expected ELF metadata and a persistent seek within the batch\n", stderr);
        return 1;
    }

    /* Run on fresh cores twice to exercise plugin setup and cleanup as well as
     * actual decompilation of the smoke test's own entry function. */
    const char *decompile[] = {"af", "pdgL", "pdg"};
    for (int repeat = 0; repeat < 2; repeat++) {
        status = r2gui_run_file(argv[0], decompile, 3, outputs, &failed_command);
        if (status != R2GUI_OK) {
            fprintf(stderr, "r2ghidra: %s\n", r2gui_status_message(status));
            return 1;
        }
        const int decompiled = strstr(outputs[1], "x86:LE:64:") &&
            strstr(outputs[1], "AARCH64:LE:64:") &&
            strchr(outputs[2], '{') && strchr(outputs[2], '}');
        for (size_t i = 0; i < 3; i++) {
            r2gui_buffer_free(outputs[i]);
        }
        if (!decompiled) {
            fputs("Expected bundled x86 and AArch64 Sleigh specs and Ghidra C output\n", stderr);
            return 1;
        }
    }

    status = r2gui_run_file("/dev/null", commands, 3, outputs, &failed_command);
    if (status != R2GUI_OPEN_FAILED || outputs[0] || outputs[1] || outputs[2] ||
        failed_command != SIZE_MAX) {
        fputs("Expected a clean failure for a non-regular file\n", stderr);
        return 1;
    }
    return 0;
}

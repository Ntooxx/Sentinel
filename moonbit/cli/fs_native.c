#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "moonbit.h"

/* Read a single line from stdin into a MoonBit Bytes object (UTF-8), stripping \r\n.
   Returns an empty Bytes on EOF. */
moonbit_bytes_t sentinel_read_stdin_line(void) {
    static char buf[8192];
    if (!fgets(buf, sizeof(buf), stdin)) {
        return moonbit_make_bytes(0, 0);
    }
    size_t len = strlen(buf);
    while (len > 0 && (buf[len - 1] == '\n' || buf[len - 1] == '\r')) {
        len--;
    }
    moonbit_bytes_t res = moonbit_make_bytes((int32_t)len, 0);
    if (len > 0) {
        memcpy(res, buf, len);
    }
    return res;
}

/* Read an entire file in ONE fopen/fread/fclose syscall.
   Returns empty Bytes on error or empty file. */
moonbit_bytes_t sentinel_read_file_bytes(moonbit_bytes_t path_bytes) {
    int32_t plen = Moonbit_array_length(path_bytes);
    char *path = (char *)malloc((size_t)plen + 1);
    if (!path) return moonbit_make_bytes(0, 0);
    memcpy(path, path_bytes, (size_t)plen);
    path[plen] = '\0';

    FILE *f = fopen(path, "rb");
    free(path);
    if (!f) {
        return moonbit_make_bytes(0, 0);
    }
    if (fseek(f, 0, SEEK_END) != 0) {
        fclose(f);
        return moonbit_make_bytes(0, 0);
    }
    long sz = ftell(f);
    if (sz <= 0) {
        fclose(f);
        return moonbit_make_bytes(0, 0);
    }
    rewind(f);
    moonbit_bytes_t res = moonbit_make_bytes((int32_t)sz, 0);
    size_t got = fread(res, 1, (size_t)sz, f);
    fclose(f);
    if ((long)got != sz) {
        moonbit_bytes_t trimmed = moonbit_make_bytes((int32_t)got, 0);
        if (got > 0) memcpy(trimmed, res, got);
        moonbit_decref(res);
        return trimmed;
    }
    return res;
}

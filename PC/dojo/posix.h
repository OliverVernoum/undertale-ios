// Before every file of the engine when it is built for the launcher: what Windows calls by another name.
#pragma once
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#undef near
#undef far
#include <direct.h>
#include <fcntl.h>
#include <io.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#define mkdir(path, ...) _mkdir(path)
#define O_NONBLOCK O_BINARY
// rename() of Windows refuses to replace a file
static inline int bsRename(const char* from, const char* to) { return MoveFileExA(from, to, MOVEFILE_REPLACE_EXISTING) ? 0 : -1; }
#define rename bsRename
static inline char* bsRealpath(const char* path) {
    char full[4096];
    DWORD length = GetFullPathNameA(path, sizeof(full), full, NULL);
    if (length == 0 || length >= sizeof(full) || GetFileAttributesA(full) == INVALID_FILE_ATTRIBUTES) return NULL;
    for (char* c = full; *c; c++) if (*c == '\\') *c = '/';
    return _strdup(full);
}
#define realpath(path, into) bsRealpath(path)

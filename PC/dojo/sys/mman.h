// As much of it as the engine uses: a whole file, read only
#pragma once
#include <windows.h>
#include <io.h>
#define PROT_READ 1
#define MAP_PRIVATE 2
#define MAP_SHARED 1
#define MAP_FAILED ((void*) -1)
static inline void* mmap(void* at, size_t size, int protection, int flags, int file, long long offset) {
    (void) at; (void) protection; (void) flags; (void) offset;
    HANDLE mapping = CreateFileMappingA((HANDLE) _get_osfhandle(file), NULL, PAGE_READONLY, 0, 0, NULL);
    if (mapping == NULL) return MAP_FAILED;
    void* view = MapViewOfFile(mapping, FILE_MAP_READ, 0, 0, size);
    CloseHandle(mapping);
    return view != NULL ? view : MAP_FAILED;
}
static inline int munmap(void* view, size_t size) { (void) size; return UnmapViewOfFile(view) ? 0 : -1; }

// Reads files out of a Godot 3 pack ("GDPC"), bare or glued to the end of a Windows .exe. The file is untrusted: every offset and
// length is checked, nothing in it is ever executed.
#ifndef BS_EXTRAS_MEWMEW_PCK_H
#define BS_EXTRAS_MEWMEW_PCK_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

typedef struct { char* path; uint64_t offset, size; } PckEntry;
typedef struct { FILE* file; PckEntry* entries; uint32_t count; } Pck;

bool Pck_open(Pck* pck, const char* path);
void Pck_close(Pck* pck);

// resPath is what the scripts use ("res://Sprites/soul.png"); its .import file is followed. True if the pack holds the data it points to.
bool Pck_has(Pck* pck, const char* resPath);

// All of these return malloc'd memory, or null if anything is wrong.
uint8_t* Pck_image(Pck* pck, const char* resPath, int32_t w, int32_t h); // RGBA, only if it has exactly this size
uint8_t* Pck_sound(Pck* pck, const char* resPath, size_t* size);         // a complete .ogg or .wav file

// An opened .translation file.
typedef struct { uint8_t* data; size_t size; } PckTexts;
bool Pck_texts(Pck* pck, const char* resPath, PckTexts* texts);
char* PckTexts_get(const PckTexts* texts, const char* key);
#endif

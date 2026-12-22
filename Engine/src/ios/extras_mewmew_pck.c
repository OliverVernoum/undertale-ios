#ifdef BS_EXTRAS
#include "extras_mewmew_pck.h"

#include <stdlib.h>
#include <string.h>

#include "common.h"
#include "stdio_compat.h"
#include "stb_image.h"

#define MAX_FILES 20000
#define MAX_FILE_SIZE (32u << 20)

// ===[ Bounds-checked reading ]===

typedef struct { const uint8_t* data; size_t size, pos; bool bad; } Reader;

static const uint8_t* take(Reader* r, uint64_t n) {
    if (r->bad || n > r->size - r->pos) {
        r->bad = true;
        return nullptr;
    }
    const uint8_t* p = r->data + r->pos;
    r->pos += (size_t) n;
    return p;
}

static uint32_t u32At(const uint8_t* p) {
    return (uint32_t) p[0] | (uint32_t) p[1] << 8 | (uint32_t) p[2] << 16 | (uint32_t) p[3] << 24;
}

static uint32_t readU32(Reader* r) {
    const uint8_t* p = take(r, 4);
    return p != nullptr ? u32At(p) : 0;
}

static uint64_t readU64(Reader* r) {
    uint64_t low = readU32(r);
    return low | (uint64_t) readU32(r) << 32;
}

// ===[ Pack ]===

static bool readFileAt(FILE* file, uint64_t offset, void* out, size_t size) {
    return fseeko(file, (off_t) offset, SEEK_SET) == 0 && fread(out, 1, size, file) == size;
}

static int compareEntries(const void* a, const void* b) {
    return strcmp(((const PckEntry*) a)->path, ((const PckEntry*) b)->path);
}

bool Pck_open(Pck* pck, const char* path) {
    memset(pck, 0, sizeof(*pck));
    if (path == nullptr || (pck->file = fopen(path, "rb")) == nullptr) return false;
    uint8_t header[88]; // magic, pack version, engine version (3), reserved (16), file count
    uint8_t trailer[12]; // pack size (8), magic
    uint64_t start = 0;
    if (fseeko(pck->file, 0, SEEK_END) != 0) goto fail;
    off_t end = ftello(pck->file);
    if (end < (off_t) sizeof(header)) goto fail;
    uint64_t fileSize = (uint64_t) end;

    if (!readFileAt(pck->file, 0, header, sizeof(header))) goto fail;
    if (memcmp(header, "GDPC", 4) != 0) {
        if (!readFileAt(pck->file, fileSize - 12, trailer, 12) || memcmp(trailer + 8, "GDPC", 4) != 0) goto fail;
        uint64_t packSize = u32At(trailer) | (uint64_t) u32At(trailer + 4) << 32;
        if (packSize > fileSize - 12) goto fail;
        start = fileSize - 12 - packSize;
        if (!readFileAt(pck->file, start, header, sizeof(header)) || memcmp(header, "GDPC", 4) != 0) goto fail;
    }
    uint32_t count = u32At(header + 84);
    if (u32At(header + 4) != 1 || u32At(header + 8) != 3 || count == 0 || count > MAX_FILES) goto fail;
    pck->entries = calloc(count, sizeof(*pck->entries));
    if (pck->entries == nullptr) goto fail;

    if (fseeko(pck->file, (off_t) (start + sizeof(header)), SEEK_SET) != 0) goto fail;
    while (pck->count < count) {
        uint8_t raw[32]; // offset, size, md5
        PckEntry* entry = &pck->entries[pck->count];
        if (fread(raw, 1, 4, pck->file) != 4) goto fail;
        uint32_t length = u32At(raw);
        if (length == 0 || length > 1024) goto fail;
        entry->path = malloc(length + 1);
        if (entry->path == nullptr) goto fail;
        pck->count++; // owned from here on
        if (fread(entry->path, 1, length, pck->file) != length || fread(raw, 1, 32, pck->file) != 32) goto fail;
        entry->path[length] = '\0';
        entry->offset = u32At(raw) | (uint64_t) u32At(raw + 4) << 32; // from the start of the whole file, also inside an .exe
        entry->size = u32At(raw + 8) | (uint64_t) u32At(raw + 12) << 32;
        if (entry->offset > fileSize || entry->size > fileSize - entry->offset) goto fail;
    }
    qsort(pck->entries, pck->count, sizeof(*pck->entries), compareEntries);
    return true;

fail:
    Pck_close(pck);
    return false;
}

void Pck_close(Pck* pck) {
    for (uint32_t i = 0; pck->count > i; i++) free(pck->entries[i].path);
    free(pck->entries);
    if (pck->file != nullptr) fclose(pck->file);
    memset(pck, 0, sizeof(*pck));
}

static const PckEntry* find(const Pck* pck, const char* path) {
    PckEntry key = { .path = (char*) path };
    return pck->count > 0 ? bsearch(&key, pck->entries, pck->count, sizeof(key), compareEntries) : nullptr;
}

static uint8_t* readEntry(Pck* pck, const char* path, size_t* size) {
    const PckEntry* entry = find(pck, path);
    if (entry == nullptr || entry->size > MAX_FILE_SIZE) return nullptr;
    uint8_t* data = malloc((size_t) entry->size + 1);
    if (data == nullptr) return nullptr;
    if (!readFileAt(pck->file, entry->offset, data, (size_t) entry->size)) {
        free(data);
        return nullptr;
    }
    data[entry->size] = '\0';
    *size = (size_t) entry->size;
    return data;
}

// "res://a.png" -> the converted file its .import text names, or the file itself if it was packed as it is
static bool resolve(Pck* pck, const char* resPath, char* out, size_t outSize) {
    char importPath[256];
    size_t size;
    if ((size_t) snprintf(importPath, sizeof(importPath), "%s.import", resPath) >= sizeof(importPath)) return false;
    char* text = (char*) readEntry(pck, importPath, &size);
    if (text == nullptr) {
        snprintf(out, outSize, "%s", resPath);
        return find(pck, out) != nullptr;
    }
    char* path = strstr(text, "\npath=\"");
    char* end = path != nullptr ? strchr(path += 7, '"') : nullptr;
    bool ok = end != nullptr && outSize > (size_t) (end - path);
    if (ok) {
        memcpy(out, path, (size_t) (end - path));
        out[end - path] = '\0';
        ok = find(pck, out) != nullptr;
    }
    free(text);
    return ok;
}

bool Pck_has(Pck* pck, const char* resPath) {
    char path[512];
    return resolve(pck, resPath, path, sizeof(path));
}

static uint8_t* readResource(Pck* pck, const char* resPath, size_t* size) {
    char path[512];
    return resolve(pck, resPath, path, sizeof(path)) ? readEntry(pck, path, size) : nullptr;
}

// ===[ .stex: "GDST", size, flags, format, then a PNG ]===

uint8_t* Pck_image(Pck* pck, const char* resPath, int32_t w, int32_t h) {
    size_t size;
    uint8_t* data = readResource(pck, resPath, &size);
    uint8_t* pixels = nullptr;
    int realW, realH, channels;
    // 20 header, mipmap count, PNG length, "PNG "
    if (data != nullptr && size > 32 && memcmp(data, "GDST", 4) == 0 && memcmp(data + 28, "PNG ", 4) == 0) {
        uint32_t length = u32At(data + 24);
        if (length > 4 && length <= size - 28) {
            int pngSize = (int) length - 4;
            if (stbi_info_from_memory(data + 32, pngSize, &realW, &realH, &channels) && realW == w && realH == h)
                pixels = stbi_load_from_memory(data + 32, pngSize, &realW, &realH, &channels, 4);
        }
    }
    free(data);
    return pixels;
}

// ===[ Binary resources ("RSRC") ]===

enum { VARIANT_NIL = 1, VARIANT_BOOL = 2, VARIANT_INT = 3, VARIANT_REAL = 4, VARIANT_STRING = 5, VARIANT_RAW_ARRAY = 31, VARIANT_INT_ARRAY = 32, VARIANT_STRING_ARRAY = 34 };

// Finds one property of the main (last) resource. On success the reader stands behind the property's type.
static bool findProperty(Reader* r, const char* wanted, uint32_t wantedType) {
    const uint8_t* magic = take(r, 4);
    if (magic == nullptr || memcmp(magic, "RSRC", 4) != 0) return false;
    if (readU32(r) != 0 || readU32(r) != 0) return false; // big endian, 64-bit reals
    take(r, 12); // engine and format version
    take(r, readU32(r)); // type
    take(r, 8 + 14 * 4);
    uint32_t nameCount = readU32(r);
    size_t names = r->pos;
    for (uint32_t i = 0; nameCount > i && !r->bad; i++) take(r, readU32(r));
    uint32_t externalCount = readU32(r);
    for (uint32_t i = 0; externalCount > i && !r->bad; i++) { take(r, readU32(r)); take(r, readU32(r)); }
    uint32_t internalCount = readU32(r);
    uint64_t offset = 0;
    for (uint32_t i = 0; internalCount > i && !r->bad; i++) { take(r, readU32(r)); offset = readU64(r); }
    if (r->bad || internalCount == 0 || offset > r->size) return false;

    r->pos = (size_t) offset;
    take(r, readU32(r)); // type
    uint32_t propertyCount = readU32(r);
    for (uint32_t i = 0; propertyCount > i && !r->bad; i++) {
        uint32_t nameIndex = readU32(r);
        uint32_t type = readU32(r);
        if (r->bad || nameIndex >= nameCount) return false;
        Reader n = { r->data, r->size, names, false };
        for (uint32_t j = 0; nameIndex > j; j++) take(&n, readU32(&n));
        uint32_t length = readU32(&n);
        const uint8_t* name = take(&n, length);
        if (name != nullptr && length == strlen(wanted) + 1 && memcmp(name, wanted, length) == 0) return type == wantedType;
        switch (type) {
            case VARIANT_NIL: break;
            case VARIANT_BOOL: case VARIANT_INT: case VARIANT_REAL: take(r, 4); break;
            case VARIANT_STRING: take(r, readU32(r)); break;
            case VARIANT_RAW_ARRAY: take(r, ((uint64_t) readU32(r) + 3) & ~(uint64_t) 3); break;
            case VARIANT_INT_ARRAY: take(r, (uint64_t) readU32(r) * 4); break;
            case VARIANT_STRING_ARRAY: {
                uint32_t count = readU32(r);
                for (uint32_t j = 0; count > j && !r->bad; j++) take(r, readU32(r));
                break;
            }
            default: return false;
        }
    }
    return false;
}

static uint32_t intProperty(const uint8_t* data, size_t size, const char* name, uint32_t type, uint32_t fallback) {
    Reader r = { data, size, 0, false };
    return findProperty(&r, name, type) && size - r.pos >= 4 ? readU32(&r) : fallback;
}

static void putU32(uint8_t* p, uint32_t v) {
    for (int i = 0; 4 > i; i++) p[i] = (uint8_t) (v >> 8 * i);
}

uint8_t* Pck_sound(Pck* pck, const char* resPath, size_t* outSize) {
    size_t size;
    uint8_t* data = readResource(pck, resPath, &size);
    uint8_t* out = nullptr;
    if (data == nullptr) return nullptr;
    Reader r = { data, size, 0, false };
    if (findProperty(&r, "data", VARIANT_RAW_ARRAY)) {
        uint32_t length = readU32(&r);
        const uint8_t* body = take(&r, length);
        if (body != nullptr && length > 4 && memcmp(body, "OggS", 4) == 0) {
            if ((out = malloc(length)) != nullptr) memcpy(out, body, *outSize = length);
        } else if (body != nullptr && length > 4 && intProperty(data, size, "format", VARIANT_INT, 0) == 1) { // 16-bit PCM: give it a .wav header
            uint32_t rate = intProperty(data, size, "mix_rate", VARIANT_INT, 44100);
            uint32_t frame = intProperty(data, size, "stereo", VARIANT_BOOL, 0) ? 4 : 2;
            length -= length % frame;
            if (rate >= 8000 && 96000 >= rate && (out = malloc(44 + length)) != nullptr) {
                memcpy(out, "RIFF....WAVEfmt \x10\0\0\0\1\0", 22);
                putU32(out + 4, 36 + length);
                putU32(out + 22, frame / 2); // channels; the rate overwrites the upper half
                putU32(out + 24, rate);
                putU32(out + 28, rate * frame);
                putU32(out + 32, frame | 16 << 16);
                memcpy(out + 36, "data", 4);
                putU32(out + 40, length);
                memcpy(out + 44, body, length);
                *outSize = 44 + length;
            }
        }
    }
    free(data);
    return out;
}

// ===[ Texts ]===

bool Pck_texts(Pck* pck, const char* resPath, PckTexts* texts) {
    texts->data = readResource(pck, resPath, &texts->size);
    return texts->data != nullptr;
}

// Short English texts are packed with smaz. This is its codebook. Copyright (c) 2006-2009, Salvatore Sanfilippo, BSD 3-clause licence.
static const char* const smaz[254] = {
    " ", "the", "e", "t", "a", "of", "o", "and", "i", "n", "s", "e ", "r", " th", " t", "in", "he", "th", "h", "he ", "to", "\r\n", "l", "s ", "d", " a", "an",
    "er", "c", " o", "d ", "on", " of", "re", "of ", "t ", ", ", "is", "u", "at", "   ", "n ", "or", "which", "f", "m", "as", "it", "that", "\n", "was", "en",
    "  ", " w", "es", " an", " i", "\r", "f ", "g", "p", "nd", " s", "nd ", "ed ", "w", "ed", "http://", "for", "te", "ing", "y ", "The", " c", "ti", "r ", "his",
    "st", " in", "ar", "nt", ",", " to", "y", "ng", " h", "with", "le", "al", "to ", "b", "ou", "be", "were", " b", "se", "o ", "ent", "ha", "ng ", "their", "\"",
    "hi", "from", " f", "in ", "de", "ion", "me", "v", ".", "ve", "all", "re ", "ri", "ro", "is ", "co", "f t", "are", "ea", ". ", "her", " m", "er ", " p",
    "es ", "by", "they", "di", "ra", "ic", "not", "s, ", "d t", "at ", "ce", "la", "h ", "ne", "as ", "tio", "on ", "n t", "io", "we", " a ", "om", ", a", "s o",
    "ur", "li", "ll", "ch", "had", "this", "e t", "g ", "e\r\n", " wh", "ere", " co", "e o", "a ", "us", " d", "ss", "\n\r\n", "\r\n\r", "=\"", " be", " e",
    "s a", "ma", "one", "t t", "or ", "but", "el", "so", "l ", "e s", "s,", "no", "ter", " wa", "iv", "ho", "e a", " r", "hat", "s t", "ns", "ch ", "wh", "tr",
    "ut", "/", "have", "ly ", "ta", " ha", " on", "tha", "-", " l", "ati", "en ", "pe", " re", "there", "ass", "si", " fo", "wa", "ec", "our", "who", "its", "z",
    "fo", "rs", ">", "ot", "un", "<", "im", "th ", "nc", "ate", "><", "ver", "ad", " we", "ly", "ee", " n", "id", " cl", "ac", "il", "</", "rt", " wi", "div",
    "e, ", " it", "whi", " ma", "ge", "x", "e c", "men", ".com",
};

static char* unpackText(const uint8_t* packed, uint32_t packedSize, uint32_t size) {
    if (size > 65536) return nullptr;
    char* out = malloc((size_t) size + 1);
    if (out == nullptr) return nullptr;
    size_t at = 0;
    Reader r = { packed, packedSize, 0, false };
    while (packedSize > r.pos && !r.bad) {
        const uint8_t* text;
        size_t length;
        if (packedSize == size) {
            text = take(&r, length = size);
        } else {
            uint8_t code = *take(&r, 1);
            if (code == 254) {
                text = take(&r, length = 1);
            } else if (code == 255) {
                const uint8_t* n = take(&r, 1);
                text = take(&r, length = n != nullptr ? (size_t) *n + 1 : 1);
            } else {
                text = (const uint8_t*) smaz[code];
                length = strlen(smaz[code]);
            }
        }
        if (text == nullptr || length > size - at) { r.bad = true; break; }
        memcpy(out + at, text, length);
        at += length;
    }
    if (r.bad) {
        free(out);
        return nullptr;
    }
    out[at] = '\0';
    return out;
}

static uint32_t hashKey(uint32_t seed, const char* key) {
    if (seed == 0) seed = 0x1000193;
    for (; *key; key++) seed = (seed * 0x1000193) ^ (uint8_t) *key;
    return seed;
}

char* PckTexts_get(const PckTexts* texts, const char* key) {
    Reader hash = { texts->data, texts->size, 0, false };
    if (!findProperty(&hash, "hash_table", VARIANT_INT_ARRAY)) { // the plain form: key, text, key, text...
        Reader r = { texts->data, texts->size, 0, false };
        if (!findProperty(&r, "messages", VARIANT_STRING_ARRAY)) return nullptr;
        uint32_t count = readU32(&r);
        for (uint32_t i = 0; count > i + 1 && !r.bad; i += 2) {
            uint32_t keySize = readU32(&r);
            const uint8_t* name = take(&r, keySize);
            uint32_t textSize = readU32(&r);
            const uint8_t* text = take(&r, textSize);
            if (text != nullptr && keySize == strlen(key) + 1 && memcmp(name, key, keySize) == 0) return unpackText(text, textSize, textSize);
        }
        return nullptr;
    }
    Reader buckets = hash, strings = hash;
    buckets.pos = strings.pos = 0;
    if (!findProperty(&buckets, "bucket_table", VARIANT_INT_ARRAY) || !findProperty(&strings, "strings", VARIANT_RAW_ARRAY)) return nullptr;
    uint32_t hashCount = readU32(&hash), bucketCount = readU32(&buckets), stringsSize = readU32(&strings);
    const uint8_t* hashTable = take(&hash, (uint64_t) hashCount * 4);
    const uint8_t* bucketTable = take(&buckets, (uint64_t) bucketCount * 4);
    const uint8_t* stringTable = take(&strings, stringsSize);
    if (hashTable == nullptr || bucketTable == nullptr || stringTable == nullptr || hashCount == 0) return nullptr;

    Reader r = { bucketTable, (size_t) bucketCount * 4, 0, false };
    uint32_t bucket = u32At(hashTable + (size_t) (hashKey(0, key) % hashCount) * 4);
    take(&r, (uint64_t) bucket * 4); // -1 (no such key) ends here too
    uint32_t elements = readU32(&r);
    uint32_t wanted = hashKey(readU32(&r), key);
    for (uint32_t i = 0; elements > i && !r.bad; i++) {
        uint32_t found = readU32(&r), offset = readU32(&r), packedSize = readU32(&r), size = readU32(&r);
        if (r.bad || found != wanted) continue;
        if (offset > stringsSize || packedSize > stringsSize - offset) return nullptr;
        return unpackText(stringTable + offset, packedSize, size);
    }
    return nullptr;
}
#endif

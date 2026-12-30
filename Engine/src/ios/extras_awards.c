#ifdef BS_EXTRAS
#include "extras_awards.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#include "bs_bridge.h"
#include "data_win.h"
#include "extras_assist.h"
#include "runner.h"
#include "utils.h"

// A condition is terms joined by &, without spaces. Each is one of
//   room=a|b*     the player is in one of these rooms; * at the end: whatever follows
//   object=a|b    one of these is in the room
//   fades=a|b     one of these is in the room and nearly invisible; looked at in every step
//   file=a|b      one of these is in the saves folder
//   beat=22|95    in the very step a battle ended and nobody died: its number (battlegroup in UNDERTALE, encounterno in DELTARUNE)
//   hits=0        how often the player was hit in that battle; never true if Assist made it easier
//   has=11        an item carried, UNDERTALE only
//   name=1, name[45]>=4   any global variable of the game; also <=, > and <
enum { ROOM, OBJECT, FILES, BEAT, HITS, HAS, FADES, VARIABLE };
enum { EQUAL, AT_LEAST, AT_MOST, MORE, LESS };
#define MOST_TERMS 4
#define MOST_AWARDS 200
typedef struct { int32_t kind, compare, index; double number; char name[40], text[160]; AssistName variable; } Term;
typedef struct { char id[64]; Term terms[MOST_TERMS]; int32_t count; bool done, told, quick; } Watched;

static Watched* gList;
static int32_t gCount;
static char* gFolder;
static struct { uint32_t tick; bool fighting, eased; int32_t battle, hits; AssistName battlegroup, encounterno, item; } g;

static bool parseTerm(const char* text, size_t length, Term* term) {
    char copy[220];
    if (length == 0 || length >= sizeof(copy)) return false;
    memcpy(copy, text, length);
    copy[length] = 0;
    size_t name = strcspn(copy, "=<>");
    if (name == 0 || copy[name] == 0) return false;
    const char* value = copy + name + 1;
    memset(term, 0, sizeof(*term));
    term->compare = copy[name] == '>' ? MORE : copy[name] == '<' ? LESS : EQUAL;
    if (term->compare != EQUAL && *value == '=') { term->compare = term->compare == MORE ? AT_LEAST : AT_MOST; value++; }
    if (*value == 0 || strlen(value) >= sizeof(term->text)) return false;
    copy[name] = 0;
    strcpy(term->text, value);
    static const char* const kinds[] = { "room", "object", "file", "beat", "hits", "has", "fades" };
    term->kind = VARIABLE;
    repeat(sizeof(kinds) / sizeof(*kinds), i) if (strcmp(copy, kinds[i]) == 0) term->kind = (int32_t) i;
    if (term->kind == ROOM || term->kind == OBJECT || term->kind == BEAT || term->kind == FADES) return term->compare == EQUAL;
    if (term->kind == FILES) return term->compare == EQUAL && strpbrk(value, "/\\") == nullptr && strstr(value, "..") == nullptr;
    char* end;
    term->number = strtod(value, &end);
    if (*end != 0) return false;
    if (term->kind != VARIABLE) return term->kind == HITS || term->compare == EQUAL;
    char* bracket = strchr(copy, '[');
    if (bracket != nullptr) {
        term->index = (int32_t) strtol(bracket + 1, &end, 10);
        if (end == bracket + 1 || strcmp(end, "]") != 0 || 0 > term->index) return false;
        *bracket = 0;
    }
    if (strlen(copy) >= sizeof(term->name) || copy[0] == 0) return false;
    strcpy(term->name, copy);
    return true;
}

static bool parse(const char* text, size_t length, Watched* award) {
    award->count = 0;
    award->quick = false;
    for (size_t at = 0; at <= length;) {
        const char* next = memchr(text + at, '&', length - at);
        size_t part = next != nullptr ? (size_t) (next - text) - at : length - at;
        if (award->count == MOST_TERMS || !parseTerm(text + at, part, &award->terms[award->count++])) return false;
        if (award->terms[award->count - 1].kind == FADES) award->quick = true;
        at += part + 1;
    }
    return award->count > 0;
}

bool bs_check_award(const char* condition) {
    Watched award;
    return condition != nullptr && parse(condition, strlen(condition), &award);
}

void bs_set_awards(const char* list) {
    free(gList);
    gList = nullptr;
    gCount = 0;
    if (list == nullptr || *list == 0) return;
    gList = safeCalloc(MOST_AWARDS, sizeof(*gList));
    while (*list != 0 && MOST_AWARDS > gCount) {
        size_t line = strcspn(list, "\n"), id = strcspn(list, " \n");
        Watched* award = &gList[gCount];
        if (id < line && id < sizeof(award->id) && parse(list + id + 1, line - id - 1, award)) {
            memcpy(award->id, list, id);
            award->id[id] = 0;
            gCount++;
        }
        list += line + (list[line] != 0);
    }
}

const char* bs_take_award(void) {
    repeat(gCount, i) {
        if (!gList[i].done || gList[i].told) continue;
        gList[i].told = true;
        return gList[i].id;
    }
    return nullptr;
}

void Awards_start(const char* savesPath) {
    Awards_stop();
    gFolder = safeStrdup(savesPath);
    g.battlegroup = (AssistName) { "battlegroup", -1, 0 };
    g.encounterno = (AssistName) { "encounterno", -1, 0 };
    g.item = (AssistName) { "item", -1, 0 };
    repeat(gCount, i) repeat(gList[i].count, t) gList[i].terms[t].variable = (AssistName) { gList[i].terms[t].name, -1, 0 };
}

void Awards_stop(void) {
    free(gFolder);
    gFolder = nullptr;
    memset(&g, 0, sizeof(g));
}

// Is `value` one of the words between the bars?
static bool isOne(const char* words, const char* value) {
    for (;;) {
        size_t length = strcspn(words, "|");
        bool open = length > 0 && words[length - 1] == '*';
        if (open ? strncmp(words, value, length - 1) == 0 : strlen(value) == length && strncmp(words, value, length) == 0) return true;
        if (words[length] == 0) return false;
        words += length + 1;
    }
}

static bool anyThere(Runner* runner, const char* words, int32_t kind) {
    char path[1200];
    struct stat known;
    for (;;) {
        int32_t length = (int32_t) strcspn(words, "|");
        if (kind == FILES) {
            if ((size_t) snprintf(path, sizeof(path), "%s/%.*s", gFolder, length, words) < sizeof(path) && stat(path, &known) == 0) return true;
        } else {
            snprintf(path, sizeof(path), "%.*s", length, words);
            if (kind == FADES ? Assist_isFaded(runner, path) : Assist_isThere(runner, path)) return true;
        }
        if (words[length] == 0) return false;
        words += length + 1;
    }
}

static bool holds(Runner* runner, Term* term, int32_t beat) {
    double value = 0;
    char number[16];
    switch (term->kind) {
        case ROOM: return isOne(term->text, runner->currentRoom->name);
        case OBJECT: case FILES: case FADES: return anyThere(runner, term->text, term->kind);
        case BEAT:
            snprintf(number, sizeof(number), "%d", beat);
            return beat >= 0 && isOne(term->text, number);
        case HITS:
            if (0 > beat || g.eased) return false;
            value = g.hits;
            break;
        case HAS:
            repeat(8, i) if (Assist_global(runner, &g.item, (int32_t) i, &value) && value == term->number) return true;
            return false;
        default:
            if (!Assist_global(runner, &term->variable, term->index, &value)) return false;
    }
    switch (term->compare) {
        case AT_LEAST: return value >= term->number;
        case AT_MOST: return value <= term->number;
        case MORE: return value > term->number;
        case LESS: return value < term->number;
        default: return value == term->number;
    }
}

void Awards_afterStep(Runner* runner) {
    if (gCount == 0 || gFolder == nullptr) return;
    const char* room = runner->currentRoom->name;
    bool undertale = runner->dataWin->gen8.wadVersion == 16;
    bool fighting = undertale ? strcmp(room, "room_battle") == 0 : Assist_isThere(runner, "obj_battlecontroller");
    int32_t beat = -1;
    if (fighting) {
        if (!g.fighting) { g.hits = 0; g.eased = false; g.battle = -1; }
        double number;
        if (Assist_global(runner, undertale ? &g.battlegroup : &g.encounterno, 0, &number)) g.battle = (int32_t) number;
        g.hits += Assist_wasHurt();
        g.eased = g.eased || Assist_eases();
    } else if (g.fighting && strstr(room, "gameover") == nullptr) {
        beat = g.battle;
    }
    g.fighting = fighting;
    bool every = 0 <= beat || g.tick++ % 15 == 0;
    repeat(gCount, i) {
        Watched* award = &gList[i];
        bool all = !award->done && (every || award->quick);
        for (int32_t t = 0; all && t < award->count; t++) all = holds(runner, &award->terms[t], beat);
        if (all) award->done = true;
    }
}
#endif

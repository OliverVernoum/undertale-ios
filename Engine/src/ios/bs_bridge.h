// C bridge between the iOS app and the Butterscotch runner.
// Every function must be called on the main thread with the app's EAGLContext current.
#ifndef BS_BRIDGE_H
#define BS_BRIDGE_H
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum { BS_FRAME_PRESENT = 0, BS_FRAME_EXIT = 1, BS_FRAME_SKIP_PRESENT = 2 } BSFrameResult;

// Reads the header only. Returns the WAD version (Undertale 1.08 = 16) or 0 if it is not a usable data.win.
// name receives the game's internal name (UNDERTALE), always NUL-terminated.
int32_t bs_probe(const char* dataWinPath, char* name, int32_t nameSize);

// savesPath must exist. hostFramebuffer is the FBO that shows on screen (never 0 on iOS). Returns false on failure.
bool bs_start(const char* dataWinPath, const char* savesPath, uint32_t hostFramebuffer);
void bs_stop(void);
bool bs_is_running(void);

// Room speed in Hz (30 in Undertale). Read every frame: games can change it.
int32_t bs_target_hz(void);

// Call once per game step, in this order: bs_begin_frame, input calls, bs_step_and_draw.
void bs_begin_frame(void);
BSFrameResult bs_step_and_draw(int32_t widthPx, int32_t heightPx, float deltaSeconds);

// GameMaker virtual key codes: Enter 13, Shift 16, Control 17, Escape 27, Left 37, Up 38, Right 39, Down 40, Z 90, X 88, C 67.
void bs_key(int32_t vk, bool down);
void bs_release_all_keys(void);
// Easier ways to play, for both games; all off (100, false) is the original. Survive restarts.
typedef struct {
    int32_t damage;    // what a hit takes, in percent: 100, 75, 50, 25, 0
    bool longMercy;    // twice as long safe after a hit
    int32_t run;       // UNDERTALE, outside of battles: 0 no, 1 while X is held, 2 always
    bool quickRetry;   // the game over scene hurries by
    bool skipText;     // X held down goes through what is said, up to the next choice
} BSAssist;
void bs_set_assist(BSAssist assist);

// Touch: a tap on the picture, in parts of the game's own 0...1 (a border left out). In a menu it chooses what was tapped, by the game's own
// keys but at once; elsewhere it is Z, or X while a line is still being typed. A swipe is one press of an arrow key. Ignored while an earlier
// one is still at work.
typedef enum {
    BS_TAP_CHOOSE = 0,
    BS_TAP_POINT, // the finger rests there or slides on: marks the choice, no more. Nothing without a menu
    BS_TAP_DROP,  // let go after BS_TAP_POINT: chooses what is there, and beside the menu nothing happens
} BSTap;
void bs_tap(float x, float y, BSTap kind);
void bs_swipe(int32_t arrow);
// False: a tap would be Z whatever it hits, and can be sent as soon as the finger is down (the bar of FIGHT wants that).
bool bs_menu_open(void);

void bs_audio_suspend(void);
void bs_audio_resume(void);
void bs_set_master_volume(float volume); // 0...1

// ===[ v2: extras. All off (0 / false) must behave exactly like the original game. ]===

// Music = streamed .ogg files; everything else is an effect. 0...1, multiplied with the master volume. Survive restarts.
void bs_set_music_volume(float volume);
// Everything that sounds plays 1...4 times as fast, for fast-forward. Any time while a game runs; every start sets it back to 1.
void bs_set_sound_speed(int32_t speed);
void bs_set_effects_volume(float volume);

// Typed text (Mettaton's essay). One Unicode code point per call; 8 = backspace. Call between bs_begin_frame and bs_step_and_draw.
void bs_text(uint32_t codepoint);
// True while the game is waiting for typed text, so the app can show the keyboard.
bool bs_wants_text(void);

typedef enum {
    BS_BORDER_OFF = 0, BS_BORDER_SIMPLE = 1, BS_BORDER_SEPIA = 2, BS_BORDER_DYNAMIC = 3, // the area-themed one
    BS_BORDER_TRUELAB = 4, BS_BORDER_CASTLE = 5, BS_BORDER_FIRE = 6, BS_BORDER_WATER = 7, BS_BORDER_TUNDRA = 8, BS_BORDER_RUINS = 9, BS_BORDER_RAD = 10
} BSBorder;

typedef enum {
    BS_TITLE_ORIGINAL = 0, BS_TITLE_RUINS, BS_TITLE_SNOWDIN, BS_TITLE_WATERFALL, BS_TITLE_HOTLAND, BS_TITLE_CORE, BS_TITLE_NEW_HOME, BS_TITLE_TRUE_LAB, BS_TITLE_COUNT,
    BS_TITLE_SHUFFLE = 100
} BSTitle;

typedef struct {
    int32_t border;           // BSBorder. When not off, the engine draws a 16:9 picture (game centred, border around it) into the given size.
    int32_t title;            // BSTitle. A locked one falls back to the original.
    bool consoleContent;      // the Dog Shrine and the other console-only content present in data.win
    bool coloredSprites;
    bool battleBackgrounds;
    bool damagedSprites;
    bool attackSigns;         // blue attacks (stand still) get stripes across, orange ones (keep moving) stripes along: not by colour alone
    bool itemInfo;            // Undertale's battles: what the chosen item does, from the game's own INFO text
    bool madMewMew;           // her door in the Dog Shrine; needs consoleContent and mewmew.pck
} BSExtras;

// The area the player is in, as a BSTitle; a battle counts as the place it was met. 0 = none (menus, the intro) or nothing is running.
int32_t bs_area(void);

// May be called at any time, also before bs_start; takes effect on the next step.
void bs_set_extras(BSExtras extras);

// Bit n set = BSTitle n unlocked, judged from the save files in savesPath (works when nothing is running). Bit 0 is always set.
uint32_t bs_unlocked_titles(const char* savesPath);

// Battle Dojo: a fixed list of practice battles.
typedef enum { BS_DOJO_REGULAR = 0, BS_DOJO_MINI, BS_DOJO_MAIN, BS_DOJO_SECRET, BS_DOJO_GENOCIDE } BSDojoKind;
typedef struct { const char* name; const char* area; BSDojoKind kind; } BSDojoBattle;
int32_t bs_dojo_count(void);
/// The most fights in one go, for both games. The same one may come again.
#define BS_DOJO_MAX 100
BSDojoBattle bs_dojo_battle(int32_t index);
// Like bs_start, but fights battles[0...count-1] one after the other with the given LV (1...20). scratchPath is an EMPTY throwaway folder: real
// saves are never read or written. healBetween as in bs_dr_dojo_start; the gear and the area's items are new for every fight then, else kept.
// bs_step_and_draw returns BS_FRAME_EXIT when the last one is won, or one is lost or fled from.
bool bs_dojo_start(const char* dataWinPath, const char* scratchPath, uint32_t hostFramebuffer, const int32_t* battles, int32_t count, int32_t level, bool healBetween);
// How many battles have been won (Mad Mew Mew's practice fight counts as one). Stays readable after bs_stop, until the next start.
int32_t bs_dojo_won(void);

// ===[ v3: mods the user supplies himself. The app only copies the files; the engine reads them in place, beside data.win. ]===

// Colour mod: any coloured-sprites data.win, of any Undertale version, stored as "colour_mod.win". Its coloured sprites replace the
// originals by NAME while BSExtras.coloredSprites is on. Only pictures are used, never its code.
// Returns how many sprites it would recolour, 0 if unusable. Safe on garbage files. Works when nothing is running.
int32_t bs_probe_colour_mod(const char* modPath, const char* dataWinPath);

// Mad Mew Mew: the Windows program "MMMP.exe" (or its .pck), stored as "mewmew.pck". Read as data, never executed.
bool bs_probe_mewmew(const char* path);
// Practice fight, same rules as bs_dojo_start (scratch folder, BS_FRAME_EXIT at the end). In the story the fight is behind the door in the
// Dog Shrine, when BSExtras.consoleContent is on and the file is present.
bool bs_mewmew_start(const char* dataWinPath, const char* scratchPath, uint32_t hostFramebuffer, int32_t level);

// Border mod: any data.win whose bg_border_* backgrounds have pictures, stored as "border_mod.win". The PC game has the border code but not
// the pictures; the mod's are used by NAME, otherwise our own. Only pictures are used, never its code.
// Returns how many border pictures it holds, 0 if unusable. Safe on garbage files. Works when nothing is running.
int32_t bs_probe_border_mod(const char* modPath);

// Update packs: files in this folder (colour_mod.win, border_mod.win, mewmew.pck, mewmew_skin.png, marks.txt) win over those beside data.win.
// The folder may be missing. Once, before the first start; NULL = none.
void bs_set_pack_folder(const char* path);
// marks.txt: where battle damage shows, see readMarks in extras_visual.c. Returns how many lines it has, -1 if one is wrong.
int32_t bs_probe_marks(const char* path);

// How Mad Mew Mew looks. RANDOM = one of the others at each fight. DETAILED uses the user's own picture
// "mewmew_skin.png" beside data.win for her standing pose and colour set 1, adjusted to it, for all others; without the file it is COLOUR_1.
typedef enum { BS_MEW_RANDOM = 0, BS_MEW_WHITE, BS_MEW_COLOUR_1, BS_MEW_DETAILED } BSMewSkin;
void bs_set_mewmew_skin(int32_t skin); // any time; takes effect at the next fight

// Sound for the app's own menus. Only while no game runs; bs_start stops it. Activate the AVAudioSession first.
// bs_menu_audio_stop ends music and blips: call it when the app goes to the background and on interruptions, start the music again after.
bool bs_menu_music_start(const char* oggPath, float volume); // loops an .ogg from the game folder
void bs_menu_music_volume(float volume);
bool bs_menu_sounds_load(const char* dataWinPath, const char* move, const char* select); // once per game folder, before the music: two sounds of the game by name
bool bs_menu_call_load(const char* dataWinPath, const char* sound); // the sound of a phone call, also from a chapter of DELTARUNE, or somebody's voice. The music goes on
typedef enum { BS_MENU_MOVE = 0, BS_MENU_SELECT = 1, BS_MENU_CALL = 2 } BSMenuSound;
void bs_menu_sound(BSMenuSound sound, float volume);         // works without music too
void bs_menu_audio_stop(void);

// The hidden "fun" value (1...100) that decides rare events. 0 = leave the save's own. Any time; rooms check it as they are entered.
// While set, the game saves it like its own, and one-time events can happen again.
void bs_set_fun_value(int32_t fun);

// ===[ v4: games in several parts (DELTARUNE), memory. Every v2 and v3 extra works in Undertale 1.08 only and is idle in any other game. ]===

// A game can start another data.win of its folder (game_change). bs_step_and_draw does that by itself, at the end of the step that asked for it:
// it takes as long as bs_start, returns BS_FRAME_SKIP_PRESENT, and the app carries on as before. Saves folder, framebuffer, volumes and settings
// stay. Every key starts released: one still held counts again from its next bs_key(..., true).
// The target must be inside the folder of the data.win given to bs_start. Otherwise, or if it is missing or unusable, the result is
// BS_FRAME_EXIT and bs_last_error says why.

// One sentence for the user on why bs_start returned false or a change of game ended in BS_FRAME_EXIT. "" after an ordinary exit.
// It stays until the next bs_start, also across bs_stop.
const char* bs_last_error(void);

// From the next start on (a change of game too): data.win is mapped instead of read into memory. Off by default.
// The file must not be changed or replaced while the game runs.
void bs_set_mapped_loading(bool on);

// While the texture pages of the game take more than this many bytes, pages not drawn for two seconds are unloaded; they load again on use.
// 0 = unlimited, the default. Pages in use are never unloaded, so the total can stay above it. Surfaces do not count.
// Works with mapped loading only (without it there is nothing to load a page from again) and never in Undertale. Any time.
void bs_set_texture_budget(uint64_t bytes);

// On a system memory warning: unloads every page the last frame did not draw, under the same two conditions.
// It makes GL calls, so not while the app is in the background.
void bs_memory_warning(void);

// ===[ v5: DELTARUNE battle dojo ]===

typedef enum { BS_DR_MAIN = 0, BS_DR_MINI, BS_DR_SECRET, BS_DR_REGULAR } BSDrKind;
typedef struct {
    const char* name; // for the menu, "Spamton NEO"
    int32_t chapter;  // 1...5
    BSDrKind kind;
} BSDrBattle;

// In story order. The list is ours, so the count and the indexes are the same whatever is installed; do not save indexes.
int32_t bs_dr_battle_count(void);
const BSDrBattle* bs_dr_battle(int32_t index); // null outside the list; the strings live forever

// Pictures for the menus out of any data.win, without starting it: list has lines "name sprite frame", each becomes outFolder/name.png, square and
// with the game's own pixels. Returns how many were made, -1 for no usable file. No GL; any thread, but not while a game runs or starts.
int32_t bs_make_icons(const char* list, const char* dataWinPath, const char* outFolder);

// Instead of bs_start: makes the app's look from the player's own Undertale, into outFolder (game_*.png and game_main.ttf). Silent, and without the
// extras. Not a game to play: call bs_look_step until it is 100, or -1 if it cannot be made; then bs_stop. framebuffer is at least 640x480.
bool bs_look_start(const char* dataWinPath, const char* scratchPath, uint32_t framebuffer, const char* outFolder);
int32_t bs_look_step(void); // one frame of the game, as fast as the caller likes

// Instead of bs_start: fights battles[0...count-1] one after the other, changing chapter by itself where needed. 1 <= count <= the whole list.
// dataWinPath is the main data.win. scratchPath is an empty folder of its own, never the saves folder.
// healBetween: the party starts every fight with full HP; otherwise HP and items carry over inside a rush.
// bs_step_and_draw returns BS_FRAME_EXIT when the last one is won, when the party loses, or with bs_last_error set if a chapter is missing.
bool bs_dr_dojo_start(const char* dataWinPath, const char* scratchPath, uint32_t hostFramebuffer, const int32_t* battles, int32_t count, bool healBetween);

// ===[ v6: practice, calm, events; all in every game ]===

// In the battle dojos and Mad Mew Mew's practice fight only; never in the story. Any time.
typedef enum { BS_PRACTICE_OFF = 0, BS_PRACTICE_NO_DAMAGE, BS_PRACTICE_ENDLESS_HP } BSPractice;
void bs_set_practice(int32_t practice);

// Softer flashes and less screen shaking. Any time.
void bs_set_calm(bool calm);

// What happened since the last call, for haptics and records. Bits: the player (or one of the party) lost HP; an enemy lost HP.
enum { BS_EVENT_HURT = 1, BS_EVENT_HIT = 2 };
uint32_t bs_take_events(void);

// Achievements. One on each line: its id, a space, and the condition, see extras_awards.c. NULL or "" = none. Before the start; not watched in the dojos.
void bs_set_awards(const char* list);
const char* bs_take_award(void); // the id of one that was just earned, each once; NULL = no more
void bs_award_sound(void); // the game's own, for getting an item
bool bs_check_award(const char* condition); // is it written correctly?

// The red soul in the battle dojos: 0xRRGGBB, 0 = red as ever, -1 = through all colours. Any time.
void bs_set_soul_colour(int32_t colour);

// Harder dojo battles, for the next start of one. Bits. The other rules of a challenge are the app's.
enum { BS_RULE_NO_ITEMS = 1 };
void bs_set_dojo_rules(uint32_t rules);

// The next picture that is shown is written there too, as a PNG of its size. bs_photo_done: since then, 0 = not yet, 1 = written, -1 = failed.
void bs_take_photo(const char* pngPath);
int32_t bs_photo_done(void);

// Between battles of a dojo and before the first: nothing is shown and the clock of a record stands still.
bool bs_dojo_waiting(void);

// The areas of DELTARUNE, for the portrait look. They go on after UNDERTALE's (BSTitle, 1...7). HandheldView has a colour for each, in this order.
typedef enum {
    BS_LOOK_HOMETOWN = 8, BS_LOOK_CASTLE_TOWN, BS_LOOK_FIELD, BS_LOOK_FOREST, BS_LOOK_CARD_CASTLE, BS_LOOK_CYBER_FIELD, BS_LOOK_CYBER_CITY, BS_LOOK_MANSION,
    BS_LOOK_TV_WORLD, BS_LOOK_BACKSTAGE, BS_LOOK_COLD_PLACE, BS_LOOK_DARK_SANCTUARY, BS_LOOK_SECOND_SANCTUARY, BS_LOOK_THIRD_SANCTUARY,
    BS_LOOK_GARDEN, BS_LOOK_CLIFFS, BS_LOOK_FLOWER_CASTLE, BS_LOOK_OPENING // the file menu and the start of chapter 1
} BSLookArea;
// The area the player is in; 0 = a room that is part of none, another game or nothing.
int32_t bs_look_area(void);
// Writes a small picture that repeats, from the area's own tiles in the running chapter, for behind the portrait controls. Takes 10 to 100 ms.
// Needs mapped loading. False where the chapter does not have the tiles.
bool bs_save_wall(int32_t area, const char* pngPath);

// How many of the battles have been won so far; equal to count after a complete win. Stays readable after bs_stop, until the next start.
int32_t bs_dr_dojo_won(void);

#ifdef __cplusplus
}
#endif
#endif

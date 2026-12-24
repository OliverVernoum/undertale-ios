// JNI between the Android app (Engine.java) and bs_bridge.h. Everything that draws, sounds or runs a game belongs on the GL thread.
#include <jni.h>
#include <GLES3/gl3.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <android/log.h>
#include "bs_bridge.h"

#define F(type, name) JNIEXPORT type JNICALL Java_com_oliververnoum_undertaleport_Engine_##name
#define ARGS JNIEnv* env, jclass cls
#define STR(j) const char* c_##j = j ? (*env)->GetStringUTFChars(env, j, NULL) : NULL
#define END(j) if (j) (*env)->ReleaseStringUTFChars(env, j, c_##j)

// ===[ The picture: the engine draws into a framebuffer of ours, which is copied to the screen as often as that wants it ]===

static GLuint gFbo, gColour;
static int gW, gH;

F(void, newContext)(ARGS) { gFbo = gColour = 0; gW = gH = 0; } // the old names died with the old context

F(jint, resize)(ARGS, jint w, jint h) {
    if (w == gW && h == gH && gFbo) return (jint) gFbo;
    if (!gFbo) { glGenFramebuffers(1, &gFbo); glGenTextures(1, &gColour); }
    GLint texture, framebuffer;
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &texture);
    glGetIntegerv(GL_FRAMEBUFFER_BINDING, &framebuffer);
    glBindTexture(GL_TEXTURE_2D, gColour);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glBindFramebuffer(GL_FRAMEBUFFER, gFbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, gColour, 0);
    bool good = glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
    glClearColor(0, 0, 0, 1);
    glDisable(GL_SCISSOR_TEST);
    glClear(GL_COLOR_BUFFER_BIT);
    glBindTexture(GL_TEXTURE_2D, (GLuint) texture);
    glBindFramebuffer(GL_FRAMEBUFFER, (GLuint) framebuffer);
    gW = w; gH = h;
    return good ? (jint) gFbo : 0;
}

// x, y from the top left of a screen of sw x sh. Without a picture: black.
F(void, present)(ARGS, jint x, jint y, jint w, jint h, jint sw, jint sh, jboolean picture) {
    GLint read, draw;
    GLboolean mask[4], scissor = glIsEnabled(GL_SCISSOR_TEST);
    GLfloat clear[4];
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &read);
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &draw);
    glGetBooleanv(GL_COLOR_WRITEMASK, mask);
    glGetFloatv(GL_COLOR_CLEAR_VALUE, clear);
    glDisable(GL_SCISSOR_TEST);
    glColorMask(1, 1, 1, 1);
    glClearColor(0, 0, 0, 1);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    if (picture && gFbo) {
        glBindFramebuffer(GL_READ_FRAMEBUFFER, gFbo);
        glBlitFramebuffer(0, 0, gW, gH, x, sh - y - h, x + w, sh - y, GL_COLOR_BUFFER_BIT, GL_NEAREST);
    }
    glBindFramebuffer(GL_READ_FRAMEBUFFER, (GLuint) read);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, (GLuint) draw);
    glColorMask(mask[0], mask[1], mask[2], mask[3]);
    glClearColor(clear[0], clear[1], clear[2], clear[3]);
    if (scissor) glEnable(GL_SCISSOR_TEST);
    (void) sw;
}

// ===[ The engine writes to stderr ]===

static void* readLog(void* arg) {
    FILE* in = fdopen((int) (intptr_t) arg, "r");
    char line[512];
    while (in && fgets(line, sizeof(line), in)) __android_log_write(ANDROID_LOG_INFO, "Butterscotch", line);
    return NULL;
}

F(void, init)(ARGS) {
    int ends[2];
    pthread_t thread;
    if (pipe(ends) != 0) return;
    dup2(ends[1], 1);
    dup2(ends[1], 2);
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (pthread_create(&thread, NULL, readLog, (void*) (intptr_t) ends[0]) == 0) pthread_detach(thread);
}

// ===[ Running a game ]===

F(jstring, probe)(ARGS, jstring path) { STR(path); char name[64]; int32_t wad = bs_probe(c_path, name, sizeof(name)); END(path);
    for (char* c = name; *c; c++) if (*c & 0x80) *c = '?'; // Java accepts no broken UTF-8
    char said[80] = "";
    if (wad != 0) snprintf(said, sizeof(said), "%d %s", (int) wad, name);
    return (*env)->NewStringUTF(env, said); }

F(jboolean, start)(ARGS, jstring data, jstring saves, jint fbo) {
    STR(data); STR(saves);
    bool ok = bs_start(c_data, c_saves, (uint32_t) fbo);
    END(data); END(saves);
    return ok;
}

// kind: 0 UNDERTALE, 1 DELTARUNE, 2 Mad Mew Mew
F(jboolean, startDojo)(ARGS, jint kind, jstring data, jstring scratch, jint fbo, jintArray battles, jint level, jboolean heal) {
    STR(data); STR(scratch);
    jsize count = (*env)->GetArrayLength(env, battles);
    jint* list = (*env)->GetIntArrayElements(env, battles, NULL);
    bool ok = kind == 2 ? bs_mewmew_start(c_data, c_scratch, (uint32_t) fbo, level)
            : kind == 1 ? bs_dr_dojo_start(c_data, c_scratch, (uint32_t) fbo, list, count, heal)
                        : bs_dojo_start(c_data, c_scratch, (uint32_t) fbo, list, count, level, heal);
    (*env)->ReleaseIntArrayElements(env, battles, list, JNI_ABORT);
    END(data); END(scratch);
    return ok;
}

F(void, stop)(ARGS) { if (bs_is_running()) bs_stop(); }
F(jboolean, isRunning)(ARGS) { return bs_is_running(); }
F(jint, hz)(ARGS) { return bs_target_hz(); }
F(void, beginFrame)(ARGS) { bs_begin_frame(); }
F(jint, step)(ARGS, jint w, jint h, jfloat seconds) { return bs_step_and_draw(w, h, seconds); }
F(void, key)(ARGS, jint vk, jboolean down) { bs_key(vk, down); }
F(void, releaseKeys)(ARGS) { bs_release_all_keys(); }
F(void, text)(ARGS, jint codepoint) { bs_text((uint32_t) codepoint); }
F(jboolean, wantsText)(ARGS) { return bs_wants_text(); }
F(void, tap)(ARGS, jfloat x, jfloat y, jint kind) { bs_tap(x, y, (BSTap) kind); }
F(void, swipe)(ARGS, jint arrow) { bs_swipe(arrow); }
F(jboolean, menuOpen)(ARGS) { return bs_menu_open(); }
F(void, audio)(ARGS, jboolean on) { if (on) bs_audio_resume(); else bs_audio_suspend(); }
F(void, memoryWarning)(ARGS) { bs_memory_warning(); }
F(jint, events)(ARGS) { return (jint) bs_take_events(); }
F(jstring, award)(ARGS) { const char* id = bs_take_award(); return id ? (*env)->NewStringUTF(env, id) : NULL; }
F(void, awardSound)(ARGS) { bs_award_sound(); }
F(jstring, error)(ARGS) { return (*env)->NewStringUTF(env, bs_last_error()); }
F(jboolean, dojoWaiting)(ARGS) { return bs_dojo_waiting(); }
F(jint, dojoWon)(ARGS, jboolean deltarune) { return deltarune ? bs_dr_dojo_won() : bs_dojo_won(); }
F(jint, area)(ARGS) { return bs_area(); }
F(jint, lookArea)(ARGS) { return bs_look_area(); }
F(jboolean, saveWall)(ARGS, jint area, jstring path) { STR(path); bool ok = bs_save_wall(area, c_path); END(path); return ok; }

// ===[ Settings ]===

F(void, volumes)(ARGS, jfloat master, jfloat music, jfloat effects) {
    bs_set_master_volume(master); bs_set_music_volume(music); bs_set_effects_volume(effects);
}
F(void, soundSpeed)(ARGS, jint speed) { bs_set_sound_speed(speed); }
F(void, assist)(ARGS, jint damage, jboolean mercy, jint run, jboolean retry, jboolean skip) {
    bs_set_assist((BSAssist) { .damage = damage, .longMercy = mercy, .run = run, .quickRetry = retry, .skipText = skip });
}
// border, title, console, coloured, backgrounds, damaged, signs, item info, Mad Mew Mew, her look, fun
F(void, extras)(ARGS, jintArray values) {
    jint v[11];
    (*env)->GetIntArrayRegion(env, values, 0, 11, v);
    bs_set_extras((BSExtras) { .border = v[0], .title = v[1], .consoleContent = v[2], .coloredSprites = v[3], .battleBackgrounds = v[4],
                               .damagedSprites = v[5], .attackSigns = v[6], .itemInfo = v[7], .madMewMew = v[8] });
    bs_set_mewmew_skin(v[9]);
    bs_set_fun_value(v[10]);
}
F(void, options)(ARGS, jboolean calm, jint soul, jint practice) { bs_set_calm(calm); bs_set_soul_colour(soul); bs_set_practice(practice); }
F(void, memory)(ARGS, jboolean mapped, jlong budget) { bs_set_mapped_loading(mapped); bs_set_texture_budget((uint64_t) budget); }
F(void, awards)(ARGS, jstring list) { STR(list); bs_set_awards(c_list); END(list); }
F(jint, unlockedTitles)(ARGS, jstring saves) { STR(saves); jint bits = (jint) bs_unlocked_titles(c_saves); END(saves); return bits; }

// ===[ Lists: "name\tarea\tkind" ]===

F(jobjectArray, battles)(ARGS, jboolean deltarune) {
    int32_t count = deltarune ? bs_dr_battle_count() : bs_dojo_count();
    jobjectArray list = (*env)->NewObjectArray(env, count, (*env)->FindClass(env, "java/lang/String"), NULL);
    for (int32_t i = 0; i < count; i++) {
        char line[256];
        if (deltarune) {
            // The same order of kinds as in UNDERTALE's list
            static const int kinds[] = { [BS_DR_MAIN] = BS_DOJO_MAIN, [BS_DR_MINI] = BS_DOJO_MINI, [BS_DR_SECRET] = BS_DOJO_SECRET, [BS_DR_REGULAR] = BS_DOJO_REGULAR };
            const BSDrBattle* b = bs_dr_battle(i);
            snprintf(line, sizeof(line), "%s\tChapter %d\t%d", b->name, (int) b->chapter, kinds[b->kind]);
        } else {
            BSDojoBattle b = bs_dojo_battle(i);
            snprintf(line, sizeof(line), "%s\t%s\t%d", b.name, b.area, (int) b.kind);
        }
        jstring text = (*env)->NewStringUTF(env, line);
        (*env)->SetObjectArrayElement(env, list, i, text);
        (*env)->DeleteLocalRef(env, text);
    }
    return list;
}

const char* bs_video_self_test(const char* small, const char* large); // video_android.c

F(jstring, videoTest)(ARGS, jstring small, jstring large) { STR(small); STR(large); jstring said = (*env)->NewStringUTF(env, bs_video_self_test(c_small, c_large)); END(small); END(large); return said; }

F(void, rules)(ARGS, jboolean noItems) { bs_set_dojo_rules(noItems ? BS_RULE_NO_ITEMS : 0); }
F(void, takePhoto)(ARGS, jstring path) { STR(path); bs_take_photo(c_path); END(path); }
F(jint, photoDone)(ARGS) { return bs_photo_done(); }
F(jboolean, lookStart)(ARGS, jstring data, jstring scratch, jint fbo, jstring out) {
    STR(data); STR(scratch); STR(out);
    bool ok = bs_look_start(c_data, c_scratch, (uint32_t) fbo, c_out);
    END(data); END(scratch); END(out);
    return ok;
}
F(jint, makeIcons)(ARGS, jstring list, jstring data, jstring out) {
    STR(list); STR(data); STR(out);
    jint made = bs_make_icons(c_list, c_data, c_out);
    END(list); END(data); END(out);
    return made;
}
F(jint, lookStep)(ARGS) { return bs_look_step(); }
// kind: 0 colours, 1 Mad Mew Mew, 2 borders. 0 = not usable
F(jint, probeMod)(ARGS, jint kind, jstring mod, jstring data) {
    STR(mod); STR(data);
    jint count = kind == 0 ? bs_probe_colour_mod(c_mod, c_data) : kind == 1 ? bs_probe_mewmew(c_mod) : bs_probe_border_mod(c_mod);
    END(mod); END(data);
    return count;
}

// ===[ Sound of the menus ]===

F(jboolean, menuSounds)(ARGS, jstring data, jstring move, jstring select) {
    STR(data); STR(move); STR(select);
    bool ok = bs_menu_sounds_load(c_data, c_move, c_select);
    END(data); END(move); END(select);
    return ok;
}
F(jboolean, menuMusic)(ARGS, jstring path, jfloat volume) { STR(path); bool ok = bs_menu_music_start(c_path, volume); END(path); return ok; }
F(void, menuVolume)(ARGS, jfloat volume) { bs_menu_music_volume(volume); }
F(jboolean, callSound)(ARGS, jstring data, jstring sound) {
    STR(data); STR(sound);
    bool ok = bs_menu_call_load(c_data, c_sound);
    END(data); END(sound);
    return ok;
}
F(void, menuSound)(ARGS, jint sound, jfloat volume) { bs_menu_sound((BSMenuSound) sound, volume); }
F(void, menuStop)(ARGS) { bs_menu_audio_stop(); }

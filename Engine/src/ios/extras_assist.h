// Help and feedback in every game: practice mode, softer flashes and shaking, hits as events, the areas and walls of the DELTARUNE portrait look.
#ifndef BS_EXTRAS_ASSIST_H
#define BS_EXTRAS_ASSIST_H
#include <stdbool.h>
#include <stdint.h>

typedef struct Runner Runner;

void Assist_start(void);                  // for each game that starts, a chapter too
void Assist_stop(void);                   // the GL context is current
void Assist_event(uint32_t event);         // for fights of our own
int32_t Assist_practice(void);
int32_t Assist_extraSteps(Runner* runner); // for quickRetry: how many more steps this frame wants
void Assist_beforeStep(Runner* runner);
void Assist_afterStep(Runner* runner, bool dojo, bool waiting); // waiting: on the way to a dojo battle, HP is being set up
void Assist_soften(uint32_t framebuffer, int32_t width, int32_t height); // over the finished picture, when it will be shown
int32_t Assist_lookArea(const Runner* runner); // a BSLookArea, 0 = part of none
bool Assist_saveWall(Runner* runner, int32_t area, const char* path); // mapped loading only

// The game's variables, by name: start with { name, -1, 0 }
typedef struct { const char* name; int32_t id; int32_t wait; } AssistName;
bool Assist_global(Runner* runner, AssistName* name, int32_t index, double* number); // false if there is no such number
bool Assist_isThere(Runner* runner, const char* object); // active in this room
bool Assist_isFaded(Runner* runner, const char* object); // there, but less than half visible
bool Assist_wasHurt(void); // in the step before
bool Assist_eases(void);   // hits are made easier to take
#endif

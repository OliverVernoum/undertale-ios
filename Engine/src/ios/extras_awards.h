// Achievements: watches the running game for conditions the app gives it (bs_set_awards). Never in a practice battle.
#ifndef BS_EXTRAS_AWARDS_H
#define BS_EXTRAS_AWARDS_H
#include <stdbool.h>
#include <stdint.h>

typedef struct Runner Runner;

void Awards_start(const char* savesPath); // for each game that starts, a chapter too
void Awards_stop(void);
void Awards_afterStep(Runner* runner);
#endif

// DELTARUNE battle dojo: engine hooks. Every one returns at once when no dojo runs.
#ifndef BS_EXTRAS_DR_DOJO_H
#define BS_EXTRAS_DR_DOJO_H
#include <stdbool.h>

typedef struct Runner Runner;

bool DrDojo_finished(Runner* runner); // end of a step, before a pending game or room change is handled: true = the run is over
void DrDojo_roomChanged(Runner* runner); // after a pending room change was handled
bool DrDojo_active(void);
bool DrDojo_waiting(void);            // on the way to the next battle: do not show the frame
void DrDojo_stop(void);
#endif

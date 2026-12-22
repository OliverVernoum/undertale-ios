// Weak stand-ins for bridge functions whose real versions are on branches not merged yet. Delete this file after the last merge.
#include "bs_bridge.h"
#include <stddef.h>
#define WEAK __attribute__((weak))
WEAK bool bs_probe_mewmew(const char* p) { (void) p; return false; }
WEAK bool bs_mewmew_start(const char* d, const char* s, uint32_t f, int32_t l) { (void) d; (void) s; (void) f; (void) l; return false; }
WEAK void bs_set_mewmew_skin(int32_t skin) { (void) skin; }

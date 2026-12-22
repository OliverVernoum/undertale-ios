// Weak stand-ins for bridge functions whose real versions are on branches not merged yet. Delete this file after the last merge.
#include "bs_bridge.h"
#include <stddef.h>
#define WEAK __attribute__((weak))
WEAK uint32_t bs_unlocked_titles(const char* savesPath) { (void) savesPath; return 1; }
WEAK int32_t bs_dojo_count(void) { return 0; }
WEAK BSDojoBattle bs_dojo_battle(int32_t index) { (void) index; return (BSDojoBattle) { "", "", false }; }
WEAK bool bs_dojo_start(const char* d, const char* s, uint32_t f, int32_t i, int32_t l) { (void) d; (void) s; (void) f; (void) i; (void) l; return false; }
WEAK int32_t bs_probe_colour_mod(const char* m, const char* d) { (void) m; (void) d; return 0; }
WEAK int32_t bs_probe_border_mod(const char* m) { (void) m; return 0; }
WEAK bool bs_probe_mewmew(const char* p) { (void) p; return false; }
WEAK bool bs_mewmew_start(const char* d, const char* s, uint32_t f, int32_t l) { (void) d; (void) s; (void) f; (void) l; return false; }
WEAK void bs_set_mewmew_skin(int32_t skin) { (void) skin; }

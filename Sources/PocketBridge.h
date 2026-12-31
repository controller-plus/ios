#include "Pocket/pocket.h"

#ifdef DEBUG
// The shelf runs its bot behind the title. Captures need the very same bot during a round.
extern const PkGame *const pk_catalog[];
extern const int pk_catalog_count;
static inline void practice_bot(PkPad *pad, int mode) {
  int choice = pk_choice();
  for (int i = 0; i < pk_catalog_count; i++) {
    const PkGame *game = pk_catalog[i];
    if ((int)game->mode == mode && choice-- == 0) {
      game->bot(pad);
      return;
    }
  }
}
#endif

#ifndef CHARACTERS_H
#define CHARACTERS_H

// Who Mario is played as. Everybody has the same moves; what is here comes on top of them.

#include "modern_moves.h"

// characters.c

void characters_reset(void);
/** Yoshi has no cap to throw: he sticks out his tongue. */
bool characters_has_tongue(void);
/** Whether this one can throw something now: the tongue is always there, and the cap may be lost. */
bool characters_can_throw(const struct MarioState *m);
/** Before Mario's action, in both kinds of movement. */
void characters_before_actions(struct MarioState *m);
/** After an action has started, with its speeds already set. */
void characters_start_action(struct MarioState *m, u32 action);
/** Before the gravity of a jump or fall: that of the modern movement, or 0 when it is the game's.
 *  Returns whether it was applied here already. */
bool characters_apply_gravity(struct MarioState *m, f32 gravity, f32 maxFallSpeed);

/** One of the things only Yoshi says. */
void characters_say(u32 voice);

// tongue.c

void tongue_reset(void);
/** Whether Yoshi can swallow it. */
bool tongue_is_food(const struct Object *obj);
/** Something is stuck to the tongue, on its way to the mouth. */
void tongue_take(struct Object *obj);
bool tongue_is_full(void);
void tongue_carry(const Vec3f tip);
void tongue_swallow(struct MarioState *m);
/** Lets go of what it was bringing. */
void tongue_drop(void);
/** What was swallowed goes through its own way of dying, unseen. Call once a tick. */
void tongue_digest(void);

#endif // CHARACTERS_H

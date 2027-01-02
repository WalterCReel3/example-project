#pragma once

#include <cstdint>
#include <string>
#include <vector>

#include <agnus/game/collide.hpp>
#include <agnus/gfx/animation.hpp>
#include <agnus/gfx/renderer/context.hpp>

//============================================================================
//
// A flat entity store
//
//     game::Entities entities;
//     const game::Entities::Id id = entities.add(actor);
//     entities.update(delta);
//     entities.draw(context, camera_x, camera_y);
//
// Position, a sprite, an update tick and a draw order. Not a component system
// and not a scene graph: this drives several animated things independently and
// hands out stable handles to them, and the rest of the game layer — collision,
// camera, input actions — sits beside it rather than inside it.
//
// An Entity also carries a collision box and a behaviour tag, but the store
// only stores them: update() integrates position and advances sprites and does
// not test the boxes, and nothing here dispatches on a tag. They live on the
// entity because that is where a caller doing either of those jobs needs to
// find them, not because this store performs them.
//
// Storage is an array of structs rather than parallel arrays. At the scale this
// runs at — tens of entities, not tens of thousands — the cache argument for a
// structure of arrays does not pay for the ergonomics it costs, and the honest
// reason to reach for one would be a measurement that does not exist yet.
//
// The store is not templated over its payload. Two consumers do not say where
// the seam between "storage" and "what is stored" belongs, and a demo that does
// not read a field pays a few unused bytes across tens of entities for the
// privilege of not guessing. See planning/2026-08-10-game-layer-and-demo/,
// decision 5.
//
//============================================================================
namespace game
{

// No behaviour attached. Negative so that a consumer enum starting at its
// natural 0 cannot collide with it.
//
// The tag is an opaque int and this module never learns what any value means:
// a demo declares its own `enum class Behaviour { Player, Frog, ... }` and
// casts once, at the spawn site. Spelling those actors out here would put one
// demo's vocabulary inside the module every other demo is meant to share.
//
// The type is signed *because* of the sentinel — the two are one decision. A
// C++ enumeration numbers from 0 unless told otherwise, so reserving 0 would
// swallow whichever actor the consumer happened to list first, and the symptom
// is that one actor stops responding while spawning, drawing and moving
// correctly. That reads as an input bug, not a tag bug.
constexpr int no_behaviour = -1;

struct Entity {
    // World pixels, not screen: draw() subtracts the camera. Doubles because
    // position integrates a velocity against a frame delta, and rounding to
    // integers every frame makes slow movement stutter.
    double x = 0.0;
    double y = 0.0;

    // Pixels per second.
    //
    // VELOCITY AND A RESOLVED POSITION ARE TWO WAYS TO DRIVE THE SAME TWO
    // MEMBERS, AND AN ENTITY USING BOTH GETS BOTH. update() integrates these
    // into (x, y) unconditionally, so a caller that resolves a position
    // against collision itself and *also* leaves a velocity set has its
    // resolved position silently advanced by velocity * delta on top. The
    // resolved position is not overwritten, it is added to, which is why the
    // symptom is a drift rather than an obviously ignored write.
    //
    // Pick one per entity. An entity the store moves sets these and does not
    // write (x, y); an entity collision moves writes (x, y) — through
    // place_box() — every step and leaves these at zero.
    double velocity_x = 0.0;
    double velocity_y = 0.0;

    gfx::AnimatedSprite sprite;

    int scale = 1;

    // Whether the sprite is drawn reversed left to right. Presentation only:
    // nothing in this module reads it but draw(), and what it stands for — a
    // facing, a recoil, nothing at all — is the consumer's business.
    //
    // The reversal is about the vertical centre line of the sprite's logical
    // frame, which is the line align_box_to_sprite() centres `box` on, so
    // changing this moves neither `box` nor where the art sits across it. The
    // sprite's atlas must be mirrorable() for anything but None; drawing
    // throws otherwise.
    gfx::Mirror mirror = gfx::Mirror::None;

    // Draw order, low to high. Ties break on y, so something further down the
    // screen draws in front — the usual 2D depth cue, and the reason this is
    // not simply insertion order.
    int layer = 0;

    // The collision box, RELATIVE TO (x, y) — not absolute world space. Use
    // world_box() to get the absolute one; do not read `box` against a tile
    // grid directly.
    //
    // Relative because (x, y) is the only position this entity has. update()
    // integrates velocity into it, so an absolute box would be a second copy
    // of the position that every mover has to remember to advance in step, and
    // when one path forgets, both members still hold perfectly valid boxes
    // that simply disagree. Storing the offset makes that state unreachable.
    //
    // Spawning stays readable despite the offset: a gfx::MapObject carries
    // x/y/width/height in map-origin pixels, which is the space (x, y) is
    // already in, so a spawn writes `entity.x = object.x; entity.y = object.y;
    // entity.box = {0.0, 0.0, object.width, object.height}`. The offset is
    // non-zero only when the box is deliberately inset from the sprite.
    //
    // Default is an empty box, which game::overlaps and game::overlaps_solid
    // both read as "there is nothing here" — so an entity nobody gave a box to
    // collides with nothing rather than being a point collider at its feet.
    Aabb box;

    // Which rule drives this entity, or no_behaviour for none. Opaque to this
    // module: see the note on no_behaviour above.
    int behaviour = no_behaviour;

    // The collision box in world space. The one place (x, y) and `box` are
    // combined, so a caller cannot get the addition backwards.
    Aabb world_box() const
    {
        return Aabb{x + box.x, y + box.y, box.width, box.height};
    }

    // Moves the entity so that world_box()'s top-left lands at
    // (world_x, world_y). The exact inverse of world_box(), and here for the
    // same reason: a caller that has resolved where the *box* must be — which
    // is what a collision step produces — would otherwise subtract `box`'s
    // offset by hand at every such site, and subtracting it the wrong way
    // presents as art drawn in the wrong place rather than as bad arithmetic.
    void place_box(double world_x, double world_y)
    {
        x = world_x - box.x;
        y = world_y - box.y;
    }

    // Offsets `box` within the current sprite frame by this module's one
    // placement convention: THE BOX IS CENTRED HORIZONTALLY ON THE LOGICAL
    // FRAME AND ITS BOTTOM EDGE IS FLUSH WITH THE LOWEST DRAWN ROW OF THE ART.
    // That is what an actor standing on a floor wants — a sprite wider than its
    // box hangs off both sides evenly, and the feet of the art are the feet of
    // the collider.
    //
    // THE TWO AXES READ DIFFERENT THINGS, AND THAT IS DELIBERATE. A frame's
    // bottom edge and its art's bottom edge are only the same row when the
    // packer trimmed nothing below the art, and a sprite anchored to the frame
    // edge plants its padding instead of its feet: it hovers by however many
    // empty rows that pose carries, and it STEPS VERTICALLY when it changes to
    // a pose that carries a different number. Horizontally there is no contact
    // point for the art to be measured against, so the logical frame — which
    // is constant across an animation — is the stable reference and the art's
    // own bounding box is not.
    //
    // Only box.x and box.y move; the extent is the collider's own and is not
    // the sprite's business. Call it before place_box() rather than after:
    // place_box() reads the offset this writes.
    //
    // The box does not move in the world. This shifts where the ART sits
    // relative to the box, and the paired place_box() then puts the box
    // exactly where the caller resolved it — so changing the anchor cannot
    // change what collides with what.
    //
    // A no-op when the sprite has nothing to show, so a frame that has not
    // resolved yet leaves the spawn's box where the spawn put it instead of
    // treating the sprite as 0x0 and shifting the collider half its own width.
    //
    // Cheap enough to call every step, and calling it every step is the
    // correct habit: the offset is derived from the frame showing now, so it
    // cannot go stale the way a value computed once at spawn does when the
    // entity plays an animation with a different logical frame size — or, now
    // that the anchor reads the art, when the pose it was computed from trims
    // differently from the one showing.
    void align_box_to_sprite();
};

class Entities
{
public:
    // A handle, not an index. Slots are reused when an entity is removed, and a
    // bare index would silently address whatever took the slot over — the kind
    // of bug that presents as one entity inheriting another's animation.
    struct Id {
        std::uint32_t index = 0;
        std::uint32_t generation = 0;

        bool operator==(const Id& rh) const
        {
            return index == rh.index && generation == rh.generation;
        }
        bool operator!=(const Id& rh) const { return !(*this == rh); }
    };

    // An Id that never refers to anything, including in a fresh store.
    static Id none() { return Id{0, 0}; }

    Id add(Entity entity);

    // Removing twice is not an error; the second call finds a stale handle.
    void remove(Id id);

    bool alive(Id id) const;

    // Null for a stale or removed handle, so a caller that keeps ids across
    // frames has something to test rather than a reference to a reused slot.
    Entity* find(Id id);
    const Entity* find(Id id) const;

    // Live entities. Not the slot count — removed slots stay allocated for
    // reuse and are not counted here.
    std::size_t size() const { return _live; }
    bool empty() const { return _live == 0; }

    void clear();

    // Advances every live sprite and integrates position from velocity.
    void update(double delta);

    // Draws every live entity, back to front, with the camera subtracted.
    // Returns the number drawn.
    //
    // Sorts an index buffer each call rather than keeping the store ordered:
    // ordering depends on y, which changes every frame for anything moving, so
    // a sorted store would be re-sorted just as often and would invalidate
    // handles while doing it. The buffer is reused between frames.
    int draw(gfx::renderer::Context& context, int camera_x, int camera_y) const;

    // Iteration over live entities, for callers that need to touch state this
    // interface does not model. Skips dead slots.
    template<typename Visitor>
    void each(Visitor visit)
    {
        for (Slot& slot : _slots) {
            if (slot.alive) {
                visit(slot.entity);
            }
        }
    }

private:
    struct Slot {
        Entity entity;
        std::uint32_t generation = 0;
        bool alive = false;
    };

    std::vector<Slot> _slots;
    std::vector<std::uint32_t> _free;
    std::size_t _live = 0;

    // Store-wide and monotonic, never reset. A per-slot counter is not enough:
    // clear() releases the slots, so the next add() would start a fresh slot at
    // generation 1 and an old handle to index 0 would match it. Handing out a
    // value that has never been used before makes every prior handle stale no
    // matter what happened to the storage. Starts at 1 so none() — {0, 0} —
    // is never a live handle.
    std::uint32_t _next_generation = 1;

    // Draw order, rebuilt per draw. Mutable because producing it is an
    // implementation detail of a const operation.
    mutable std::vector<std::uint32_t> _order;
};

} // namespace game

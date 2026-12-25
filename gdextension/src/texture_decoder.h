#pragma once

#include <godot_cpp/classes/image.hpp>

#include "sm64_bridge.h"

// Converts the raw N64 texels of a material to RGBA8. Returns null if the
// format is not used by the game's levels.
godot::Ref<godot::Image> decode_texture(const SM64MeshMaterial &p_material);

#pragma once

#include <SDL_surface.h>

#include <wreel/gfx/renderer/context.hpp>
#include <wreel/gfx/renderer/texture.hpp>

#include <memory>
#include <string>

namespace app
{

using Sheet = std::unique_ptr<SDL_Surface, void (*)(SDL_Surface*)>;

// Loads the sheet a document names, resolving it beside the other assets rather
// than relative to the document: the flat data/ layout makes those the same
// place, and rig::asset_path is what survives a launcher changing directory.
// Throws std::runtime_error if it cannot be loaded.
Sheet load_sheet(const std::string& image_path);

// load_sheet(), uploaded as a texture. The surface is freed however the upload
// goes, since Texture copies the pixels and does not adopt it.
gfx::renderer::Texture upload_sheet(gfx::renderer::Context& context,
                                    const std::string& image_path);

} // namespace app

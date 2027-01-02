#include <agnus/app/sheet.hpp>

#include <agnus/loaders/image.hpp>
#include <agnus/rig/assets.hpp>
#include <agnus/util/format.hpp>

#include <stdexcept>

namespace app
{

Sheet load_sheet(const std::string& image_path)
{
    Sheet image(loaders::load_image(rig::asset_path(image_path)),
                SDL_FreeSurface);

    if (!image) {
        throw std::runtime_error(
            util::format("could not load sheet %s", image_path.c_str()));
    }

    return image;
}

gfx::renderer::Texture upload_sheet(gfx::renderer::Context& context,
                                    const std::string& image_path)
{
    const Sheet image = load_sheet(image_path);

    return gfx::renderer::Texture(context, image.get());
}

} // namespace app

/// What the shaders of all scenes share.
///
/// They are compiled when a scene is first used, not when the app is built. For that, Xcode would need an
/// extra component that isn't part of a normal installation. macOS keeps the result for the next time.
nonisolated enum SceneShader {
    static let common = """
        #include <metal_stdlib>
        using namespace metal;

        /// Everything a scene depends on, see `SceneMoment`. Lengths are measured in heights of the display:
        /// x runs from 0 on the left, y from 0 at the top to 1 at the bottom.
        struct Moment {
            float2 size;
            float2 pointer;
            float2 velocity;
            float presence;
            float time;
        };

        /// All movements repeat after this many seconds.
        constant float loop = \(WallpaperScene.loop);

        float aspect(constant Moment &now) { return now.size.x / now.size.y; }

        /// An angle that turns `times` times until everything repeats. Only whole numbers keep the loop closed.
        float turns(constant Moment &now, float times) { return now.time / loop * times * 2 * M_PI_F; }

        // MARK: Chance

        /// Mixes up the bits of a number, so that neighbors have nothing in common.
        uint scramble(uint n) {
            n = (n ^ n >> 16) * 0x85ebca6b;
            n = (n ^ n >> 13) * 0xc2b2ae35;
            return n ^ n >> 16;
        }

        /// From 0 to 1, and always the same for the same two numbers.
        float chance(uint copy, uint question) {
            return float(scramble(copy * 0x9e3779b9 + scramble(question))) / 4294967296.0;
        }

        // MARK: Shapes

        struct Pixel {
            float4 position [[position]];
            /// Where it is on the display.
            float2 at;
        };

        float4 onDisplay(float2 at, constant Moment &now) {
            return float4(at.x / aspect(now) * 2 - 1, 1 - at.y * 2, 0, 1);
        }

        /// One triangle that covers the whole display.
        vertex Pixel everywhere(uint corner [[vertex_id]], constant Moment &now [[buffer(0)]]) {
            float2 at = float2((corner << 1) & 2, corner & 2);
            Pixel pixel;
            pixel.position = float4(at.x * 2 - 1, 1 - at.y * 2, 0, 1);
            pixel.at = at * float2(aspect(now), 1);
            return pixel;
        }

        /// The corners of a rectangle, from -1 to 1.
        float2 cornerOfQuad(uint corner) { return float2(corner & 1, corner >> 1) * 2 - 1; }

        /// Hides the steps between similar colors by moving each pixel up or down by less than one step.
        float3 dithered(float3 color, float2 position) {
            uint2 pixel = uint2(position);
            return color + (chance(pixel.x, pixel.y) - 0.5) / 512;
        }
        """
}

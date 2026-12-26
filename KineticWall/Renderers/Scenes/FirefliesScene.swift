/// Fireflies above a meadow at dusk. They gather around the pointer, and the grass bends away from it.
nonisolated enum FirefliesScene {
    private static let blades = 330

    static let layers = [
        SceneLayer(vertex: "everywhere", fragment: "dusk", corners: 3),
        SceneLayer(vertex: "distantFirefly", fragment: "glow", copies: 55),
        SceneLayer(vertex: "grass", fragment: "blade", corners: 14, copies: blades),
        SceneLayer(vertex: "firefly", fragment: "glow", copies: 34),
    ]

    static let shader = """
        // MARK: Sky and hills

        /// The height of a chain of hills, made of three waves.
        float ridge(float x, float seed) {
            return sin(x * 2.1 + seed) * 0.5 + sin(x * 4.7 + seed * 2.3) * 0.25 + sin(x * 11.3 + seed * 4.1) * 0.08;
        }

        fragment float4 dusk(Pixel in [[stage_in]], constant Moment &now [[buffer(0)]]) {
            float2 at = in.at;
            float3 color = mix(float3(0.022, 0.030, 0.105), float3(0.060, 0.120, 0.250), smoothstep(0.0, 0.42, at.y));
            color = mix(color, float3(0.230, 0.300, 0.400), smoothstep(0.30, 0.62, at.y));
            // The last light, where the sun has set.
            float2 sunset = (at - float2(aspect(now) * 0.68, 0.66)) * float2(0.75, 2.1);
            color += float3(0.560, 0.270, 0.120) * exp(-dot(sunset, sunset) * 5.5);

            // One star at most in each cell of a grid.
            float2 cell = floor(at * 26), inCell = fract(at * 26);
            uint star = uint(cell.x) * 131 + uint(cell.y);
            if (chance(star, 1) > 0.80) {
                float2 place = 0.2 + 0.6 * float2(chance(star, 2), chance(star, 3));
                float twinkle = 0.7 + 0.3 * sin(turns(now, 150 + floor(chance(star, 4) * 200)) + star);
                float size = mix(0.035, 0.075, pow(chance(star, 5), 4));
                color += float3(0.75, 0.82, 1.0) * twinkle * smoothstep(size, 0, distance(inCell, place)) * smoothstep(0.42, 0.05, at.y) * 0.8;
            }

            // Hills from far to near, each one darker, with mist in front of it.
            float edge = 1.5 / now.size.y;
            for (int row = 0; row < 3; row++) {
                float depth = row / 2.0;
                float top = mix(0.60, 0.80, depth) - ridge(at.x * mix(1.5, 0.8, depth) + row * 3.1, 1.7 + row * 2.6) * mix(0.050, 0.085, depth);
                float3 hill = mix(float3(0.120, 0.180, 0.270), float3(0.020, 0.052, 0.070), depth);
                float mist = smoothstep(top, top + 0.24, at.y) * (1 - depth * 0.45);
                hill = mix(hill, mix(float3(0.250, 0.330, 0.400), float3(0.105, 0.185, 0.205), depth), mist * 0.75);
                color = mix(color, hill, smoothstep(top - edge, top + edge, at.y));
            }
            return float4(dithered(color, in.position.xy), 1);
        }

        // MARK: Grass

        struct Blade {
            float4 position [[position]];
            /// From -1 on its left edge to 1 on its right.
            float across;
            float3 color;
        };

        vertex Blade grass(uint corner [[vertex_id]], uint copy [[instance_id]], constant Moment &now [[buffer(0)]]) {
            float up = (corner / 2) / 6.0, across = float(corner & 1) * 2 - 1;
            // The rows are drawn from back to front, and the front is taller.
            float front = fract((copy + 0.5) / \(blades).0 / aspect(now));
            float x = chance(copy, 1) * (aspect(now) + 0.1) - 0.05;
            float height = mix(0.08, 0.23, front) * mix(0.55, 1.15, chance(copy, 2));

            float wind = sin(turns(now, 130) + x * 2.6) * 0.055 + sin(turns(now, 233) + x * 6.1 + copy) * 0.018;
            float lean = (chance(copy, 3) - 0.5) * 0.12 + wind;
            float2 tip = float2(x + lean, 1.03 - height), fromPointer = tip - now.pointer;
            float near = now.presence * exp(-dot(fromPointer, fromPointer) * 26);
            lean += near * (0.13 * fromPointer.x / (abs(fromPointer.x) + 0.05) + now.velocity.x * 0.05);

            float width = mix(0.0024, 0.0050, front) * (1 - up * up);
            float2 at = float2(x + lean * up * up + across * width, 1.03 - height * up * (1 - 0.35 * abs(lean) * up));
            Blade blade;
            blade.position = onDisplay(at, now);
            blade.across = across;
            blade.color = mix(float3(0.048, 0.105, 0.105), float3(0.004, 0.014, 0.018), sqrt(front)) * (0.7 + 0.5 * up);
            return blade;
        }

        fragment float4 blade(Blade in [[stage_in]]) {
            float cover = smoothstep(1, 1 - min(fwidth(in.across) * 1.5, 0.9), abs(in.across));
            return float4(in.color, 1) * cover;
        }

        // MARK: Fireflies

        struct Glow {
            float4 position [[position]];
            float2 inside;
            float3 color;
            float light;
        };

        /// - Parameter depth: From 0 far away to 1 right in front.
        Glow placeFirefly(uint corner, uint copy, float depth, constant Moment &now) {
            float2 at = float2(chance(copy, 1) * (aspect(now) + 0.2) - 0.1, mix(0.30, 0.95, sqrt(chance(copy, 2))));
            // Each one flies its own loops.
            float wide = mix(0.05, 0.13, chance(copy, 3)), start = chance(copy, 4) * 2 * M_PI_F;
            float round = 18 + floor(chance(copy, 5) * 26);
            at += wide * float2(sin(turns(now, round) + start), 0.6 * cos(turns(now, round * 2 + 3) + start * 1.7));
            at += 0.018 * float2(cos(turns(now, round * 5 + 1) + start * 3.1), sin(turns(now, round * 4 + 7) + start));

            // Those nearby come to the pointer and circle around it.
            float2 fromPointer = at - now.pointer;
            float curious = now.presence * smoothstep(0.55, 0.05, length(fromPointer)) * mix(0.35, 0.9, chance(copy, 6));
            float angle = turns(now, 60 + floor(chance(copy, 7) * 70)) * (chance(copy, 8) > 0.5 ? 1 : -1) + start;
            at = mix(at, now.pointer + float2(cos(angle), sin(angle)) * mix(0.025, 0.13, chance(copy, 9)), curious);

            // They light up slowly and stay dark for a while.
            float blink = 0.5 + 0.5 * sin(turns(now, 150 + floor(chance(copy, 10) * 130)) + start * 5);
            float light = smoothstep(0.25, 0.95, blink) * 0.93 + 0.07;
            light = mix(light, 1, curious * 0.6);

            float2 inside = cornerOfQuad(corner);
            float size = mix(0.016, 0.085, depth) * mix(0.8, 1.2, chance(copy, 11));
            Glow glow;
            glow.position = onDisplay(at + inside * size, now);
            glow.inside = inside;
            glow.color = mix(float3(0.95, 1.00, 0.36), float3(1.00, 0.78, 0.30), chance(copy, 12));
            glow.light = light * mix(0.6, 1.0, depth);
            return glow;
        }

        vertex Glow distantFirefly(uint corner [[vertex_id]], uint copy [[instance_id]], constant Moment &now [[buffer(0)]]) {
            return placeFirefly(corner, copy + 1000, chance(copy, 20) * 0.25, now);
        }

        vertex Glow firefly(uint corner [[vertex_id]], uint copy [[instance_id]], constant Moment &now [[buffer(0)]]) {
            return placeFirefly(corner, copy, 0.35 + 0.65 * chance(copy, 20), now);
        }

        fragment float4 glow(Glow in [[stage_in]]) {
            float away = dot(in.inside, in.inside);
            float core = exp(-away * 90), halo = exp(-away * 9) * 0.34 * saturate(1 - away);
            // A bright core looks white, however colorful its light is.
            return float4((in.color * (core + halo) + core * core * 0.5) * in.light, 0);
        }
        """
}

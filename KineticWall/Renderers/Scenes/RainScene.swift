/// Rain on a street at night, with the lights of a city out of focus. The pointer is an invisible umbrella:
/// drops burst on it, and the ground below stays dry.
nonisolated enum RainScene {
    private static let drops = 520

    static let layers = [
        SceneLayer(vertex: "everywhere", fragment: "night", corners: 3),
        SceneLayer(vertex: "reflection", fragment: "shimmer", copies: 46),
        SceneLayer(vertex: "cityLight", fragment: "blurredLight", copies: 46),
        SceneLayer(vertex: "ripple", fragment: "ring", copies: drops),
        SceneLayer(vertex: "streak", fragment: "water", copies: drops),
        SceneLayer(vertex: "splash", fragment: "droplet", copies: drops * 3),
    ]

    static let shader = """
        /// Where the street begins.
        constant float horizon = 0.62;

        // MARK: Street and lights

        fragment float4 night(Pixel in [[stage_in]], constant Moment &now [[buffer(0)]]) {
            float2 at = in.at;
            float3 sky = mix(float3(0.012, 0.018, 0.040), float3(0.085, 0.070, 0.115), smoothstep(0.10, horizon, at.y));
            float3 street = mix(float3(0.060, 0.056, 0.088), float3(0.010, 0.014, 0.026), smoothstep(horizon, 1.0, at.y));
            float3 color = mix(sky, street, smoothstep(horizon - 0.012, horizon + 0.012, at.y));
            // Haze above the street, lit by the city.
            float haze = (at.y - horizon) * 7;
            color += float3(0.115, 0.070, 0.060) * exp(-haze * haze);
            return float4(dithered(color, in.position.xy), 1);
        }

        struct CityLight { float2 at; float size; float3 color; };

        CityLight placeCityLight(uint copy, constant Moment &now) {
            CityLight light;
            float height = pow(chance(copy, 2), 2.2);
            light.at = float2(chance(copy, 1) * (aspect(now) + 0.1) - 0.05, horizon - 0.015 - height * 0.40);
            light.size = mix(0.014, 0.050, pow(chance(copy, 3), 1.6));
            float hue = chance(copy, 4);
            light.color = hue < 0.46 ? float3(1.00, 0.62, 0.25) : hue < 0.62 ? float3(1.00, 0.26, 0.20)
                : hue < 0.82 ? float3(0.55, 0.78, 1.00) : hue < 0.92 ? float3(0.25, 0.90, 0.75) : float3(0.95, 0.40, 0.85);
            float breath = 0.90 + 0.10 * sin(turns(now, 40 + floor(chance(copy, 5) * 90)) + copy);
            light.color *= breath * mix(0.16, 0.50, chance(copy, 6));
            return light;
        }

        struct Light {
            float4 position [[position]];
            float2 inside;
            float2 at;
            float3 color;
        };

        vertex Light cityLight(uint corner [[vertex_id]], uint copy [[instance_id]], constant Moment &now [[buffer(0)]]) {
            CityLight city = placeCityLight(copy, now);
            Light light;
            light.inside = cornerOfQuad(corner);
            light.at = city.at + light.inside * city.size;
            light.position = onDisplay(light.at, now);
            light.color = city.color;
            return light;
        }

        /// A disc with a slightly brighter rim, as a lens draws lights that are out of focus.
        fragment float4 blurredLight(Light in [[stage_in]]) {
            float away = length(in.inside), rim = smoothstep(0.55, 0.92, away) * 0.45;
            return float4(in.color * (0.75 + rim) * smoothstep(1.0, 0.88, away), 0);
        }

        vertex Light reflection(uint corner [[vertex_id]], uint copy [[instance_id]], constant Moment &now [[buffer(0)]]) {
            CityLight city = placeCityLight(copy, now);
            Light light;
            light.inside = cornerOfQuad(corner);
            float length = 0.09 + city.size * 3.2;
            light.at = float2(city.at.x, horizon + (horizon - city.at.y) * 0.75 + length * 0.7);
            light.at += light.inside * float2(city.size * 1.5, length);
            light.position = onDisplay(light.at, now);
            light.color = city.color;
            return light;
        }

        /// Wet asphalt breaks a reflection into short horizontal pieces.
        fragment float4 shimmer(Light in [[stage_in]], constant Moment &now [[buffer(0)]]) {
            float down = (in.at.y - horizon) / (1 - horizon);
            float fine = in.at.y * mix(420, 130, down);
            float wave = 0.62 * sin(fine + turns(now, 260) + sin(in.at.x * 23 + turns(now, 90)) * 2.5)
                + 0.38 * sin(fine * 0.61 - turns(now, 170) + sin(in.at.x * 41 - turns(now, 130)) * 1.9);
            float2 inside = in.inside + float2(wave * 0.22, 0);
            float shape = exp(-inside.x * inside.x * 5 - inside.y * inside.y * 3);
            shape *= smoothstep(1.0, 0.6, abs(in.inside.x)) * smoothstep(1.0, 0.6, abs(in.inside.y));
            return float4(in.color * shape * (0.45 + 0.25 * wave) * smoothstep(-0.02, 0.05, down), 0);
        }

        // MARK: Drops

        /// How far the wind carries a drop to the side on its way down by one height.
        constant float slant = -0.075;

        /// One drop: it falls, hits the street or the umbrella, and begins again somewhere else.
        struct Drop {
            /// From 0 far away to 1 right in front.
            float depth;
            float speed;
            /// Where it ends.
            float2 end;
            bool hitsUmbrella;
            /// Seconds since it has hit. Negative while it falls.
            float age;
            uint chances;
        };

        Drop dropOf(uint copy, constant Moment &now) {
            Drop drop;
            drop.depth = chance(copy, 1);
            drop.speed = mix(1.15, 2.30, drop.depth);
            float ground = mix(horizon + 0.03, 1.10, pow(drop.depth, 1.4));
            float top = -0.12, fall = (ground - top) / drop.speed;

            // It falls a whole number of times until everything repeats.
            float rounds = floor(loop / (fall + 0.75));
            float progress = now.time / loop * rounds + chance(copy, 2);
            uint round = uint(progress) % uint(rounds);
            float since = fract(progress) * loop / rounds;
            drop.chances = scramble(copy * 7919 + round);

            float landing = chance(drop.chances, 3) * (aspect(now) + 0.2) - 0.1;
            drop.end = float2(landing, ground);
            drop.hitsUmbrella = false;

            // The umbrella is as wide as the scene notices the pointer, so it opens and closes slowly.
            float radius = 0.17 * now.presence;
            float2 middle = now.pointer + float2(0, 0.02);
            float beside = landing + slant * (middle.y - radius * 0.4 - ground) - middle.x;
            if (radius > 0.004 && abs(beside) < radius) {
                float roof = middle.y - sqrt(radius * radius - beside * beside) * 0.62;
                if (roof < ground && roof > top) {
                    drop.end = float2(middle.x + beside, roof);
                    drop.hitsUmbrella = true;
                }
            }
            drop.age = since - (drop.end.y - top) / drop.speed;
            return drop;
        }

        struct Water {
            float4 position [[position]];
            float2 inside;
            float light;
        };

        vertex Water streak(uint corner [[vertex_id]], uint copy [[instance_id]], constant Moment &now [[buffer(0)]]) {
            Drop drop = dropOf(copy, now);
            float2 inside = cornerOfQuad(corner);
            // Its lower end stops where it hits, and the upper one catches up.
            float head = min(0.0, drop.age * drop.speed), tail = min(0.0, drop.age * drop.speed - drop.speed * 0.036);
            float along = mix(tail, head, inside.y * 0.5 + 0.5);
            float2 at = drop.end + float2(slant * along + inside.x * mix(0.0008, 0.0021, drop.depth), along);
            Water water;
            water.position = onDisplay(at, now);
            water.inside = inside;
            water.light = mix(0.10, 0.34, drop.depth);
            return water;
        }

        fragment float4 water(Water in [[stage_in]]) {
            float shape = (1 - in.inside.x * in.inside.x) * smoothstep(-1.0, 0.7, in.inside.y);
            return float4(float3(0.62, 0.74, 0.92) * in.light * shape, 0);
        }

        vertex Water ripple(uint corner [[vertex_id]], uint copy [[instance_id]], constant Moment &now [[buffer(0)]]) {
            Drop drop = dropOf(copy, now);
            Water water;
            water.inside = cornerOfQuad(corner);
            float grown = drop.age / 0.62;
            bool isVisible = grown > 0 && grown < 1 && !drop.hitsUmbrella;
            float size = isVisible ? mix(0.012, 0.070, drop.depth) * sqrt(grown) : 0;
            water.position = onDisplay(drop.end + water.inside * size * float2(1, 0.27), now);
            water.light = (1 - grown) * (1 - grown) * mix(0.16, 0.42, drop.depth);
            return water;
        }

        fragment float4 ring(Water in [[stage_in]]) {
            float away = length(in.inside);
            float line = smoothstep(0.62, 0.86, away) * smoothstep(1.0, 0.90, away);
            // A second, fainter ring follows inside of the first.
            line += 0.25 * smoothstep(0.25, 0.42, away) * smoothstep(0.60, 0.46, away);
            return float4(float3(0.60, 0.70, 0.88) * in.light * line, 0);
        }

        /// Three droplets fly off from each drop that hits the umbrella, or the street close by.
        vertex Water splash(uint corner [[vertex_id]], uint copy [[instance_id]], constant Moment &now [[buffer(0)]]) {
            Drop drop = dropOf(copy / 3, now);
            uint own = drop.chances + copy % 3 * 101;
            Water water;
            water.inside = cornerOfQuad(corner);
            float life = drop.hitsUmbrella ? 0.34 : 0.20, grown = drop.age / life;
            bool isVisible = grown > 0 && grown < 1 && (drop.hitsUmbrella || drop.depth > 0.45);
            float2 flight = float2((chance(own, 11) - 0.5) * 0.44, -mix(0.10, 0.34, chance(own, 12)));
            // On the umbrella, they slide off to the side they hit.
            if (drop.hitsUmbrella) flight.x += (drop.end.x - now.pointer.x) * 1.7;
            flight *= mix(0.5, 1.0, drop.depth);
            float2 at = drop.end + flight * drop.age + float2(0, 1.25) * drop.age * drop.age;
            float size = isVisible ? mix(0.0011, 0.0027, drop.depth) * (1 - 0.4 * grown) : 0;
            water.position = onDisplay(at + water.inside * size, now);
            water.light = (1 - grown * grown) * mix(0.30, 0.75, drop.depth);
            return water;
        }

        fragment float4 droplet(Water in [[stage_in]]) {
            return float4(float3(0.72, 0.82, 1.00) * in.light * saturate(1 - dot(in.inside, in.inside)), 0);
        }
        """
}

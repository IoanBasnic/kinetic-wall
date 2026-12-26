/// Colors that flow into each other like silk. The pointer pushes the folds aside and warms them up.
nonisolated enum DriftScene {
    static let layers = [SceneLayer(vertex: "everywhere", fragment: "drift", corners: 3)]

    static let shader = """
        fragment float4 drift(Pixel in [[stage_in]], constant Moment &now [[buffer(0)]]) {
            float2 fromPointer = in.at - now.pointer;
            float near = now.presence * exp(-dot(fromPointer, fromPointer) * 9);

            float2 p = (in.at - float2(aspect(now), 1) / 2) * 2.1;
            p += near * (fromPointer * 1.6 - now.velocity * 0.2);

            // Each round bends the plane along waves that are finer than the ones before. Colors that would lie
            // side by side end up in long folds.
            for (int round = 1; round <= 6; round++) {
                float fine = round;
                p += float2(
                    sin(fine * p.y * 1.25 + turns(now, 13 + 5 * round) + fine * 1.7),
                    cos(fine * p.x * 1.05 - turns(now, 17 + 4 * round) + fine * 2.9)
                ) * 0.68 / fine;
            }

            float broad = 0.5 + 0.5 * sin(p.x * 1.1 + p.y * 0.7 + turns(now, 11));
            float cross = 0.5 + 0.5 * sin(p.y * 1.5 - p.x * 0.7 - turns(now, 19) + 1.3);
            float fold = 0.5 + 0.5 * sin((p.x + p.y) * 1.9 + turns(now, 23));

            float3 ink = float3(0.050, 0.070, 0.240), sea = float3(0.040, 0.470, 0.640);
            float3 violet = float3(0.460, 0.230, 0.780), coral = float3(1.000, 0.450, 0.420), sand = float3(1.000, 0.820, 0.620);
            float3 color = mix(ink, sea, smoothstep(0.1, 0.9, broad));
            color = mix(color, violet, smoothstep(0.3, 0.95, cross) * 0.9);
            color = mix(color, coral, smoothstep(0.35, 0.95, cross * fold + near * 0.25) * 0.95);
            color = mix(color, sand, smoothstep(0.5, 1.0, cross * fold * broad + near * near * 0.3));

            // The folds as a landscape with the light from the upper left.
            float height = fold + 0.7 * broad + 0.5 * cross;
            float2 slope = float2(dfdx(height), dfdy(height)) * now.size.y;
            float light = dot(normalize(float3(-slope * 0.12, 1)), normalize(float3(-0.45, -0.6, 0.75)));
            color *= 0.55 + 0.75 * saturate(light);
            color += pow(saturate(light), 14) * 0.10;

            float2 edge = in.at / float2(aspect(now), 1) * 2 - 1;
            color *= 1 - 0.22 * dot(edge * edge, edge * edge);
            return float4(dithered(color, in.position.xy), 1);
        }
        """
}

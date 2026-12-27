// Part of level_mesh.cpp: vertices and lights as the ROM has them.

static void load_vertices(s32 count, s32 dest, const void *src) {
    Mat4 *m = &sState.mtx[sState.mtxDepth];
    const u32 *words = (const u32 *) src;
    if (is_literal(src)) {
        return;
    }
    for (s32 i = 0; i < count; i++, dest++, words += 4) {
        if (dest < 0 || dest >= MAX_VERTICES) {
            continue;
        }
        const f32 position[3] = { (f32) (s16) (words[0] >> 16), (f32) (s16) words[0], (f32) (s16) (words[1] >> 16) };
        const s16 texture[2] = { (s16) (words[2] >> 16), (s16) words[2] };
        const u8 color[4] = { (u8) (words[3] >> 24), (u8) (words[3] >> 16), (u8) (words[3] >> 8), (u8) words[3] };
        struct LoadedVertex *d = &sState.vertices[dest];

        d->lit = (sState.geometryMode & G_LIGHTING) != 0;
        for (s32 axis = 0; axis < 3; axis++) {
            d->pos[axis] = position[0] * (*m)[0][axis] + position[1] * (*m)[1][axis] + position[2] * (*m)[2][axis]
                           + (*m)[3][axis];
            d->normal[axis] = (s8) color[0] * (*m)[0][axis] + (s8) color[1] * (*m)[1][axis]
                              + (s8) color[2] * (*m)[2][axis];
        }
        d->uv[0] = texture[0] * sState.texScaleS >> 16;
        d->uv[1] = texture[1] * sState.texScaleT >> 16;
        memcpy(d->color, d->lit ? sState.lights[0].col : color, 3);
        d->color[3] = color[3];
    }
}

static void read_light_color(const void *address, u8 *out) {
    if (!is_literal(address)) {
        const u32 word = *(const u32 *) address;
        out[0] = word >> 24;
        out[1] = word >> 16;
        out[2] = word >> 8;
    }
}

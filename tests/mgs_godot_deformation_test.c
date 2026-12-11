#include "mgs_native.h"
#include "mgs_godot_deformation.h"
#include "libdg/libdg.h"
#include <assert.h>
#include <stdio.h>

int MgsGodotSceneEnabled(void) { return 1; }

int main(void)
{
    struct { DG_DEF definition; DG_MDL parts[3]; } asset = {0};
    SVECTOR root[] = {{10, 20, 30, -1}, {100, 200, 300, -1}};
    SVECTOR child[] = {{1, 2, 3, 1}, {4, 5, 6, -1}};
    SVECTOR grandchild[] = {{7, 8, 9, 0}, {10, 11, 12, -1}};
    unsigned char indices[3][4] = {{0, 1, 0, 1}, {0, 1, 0, 1}, {0, 1, 0, 1}};
    SVECTOR *vertices[] = {root, child, grandchild};
    asset.definition.n_models = 2;
    asset.definition.n_x_models = 3;
    for (int part = 0; part < 3; ++part) {
        asset.parts[part] = (DG_MDL){.n_faces = 1, .n_verts = 2, .parent = part - 1,
            .extend = -1, .verts = vertices[part], .vindices = indices[part]};
    }
    asset.parts[1].extend = 2;
    for (int part = 0; part < 3; ++part) {
        MgsGodotCaptureVertexOwners(&asset.definition, part);
        if (part) {
            vertices[part][0].pad = 52;
            indices[part][0] |= 0x80;
        }
    }
    MgsGodotTrackDeformation(&asset.definition);
    uint32_t size;
    uint64_t first, second;
    const float *deltas = MgsGodotDeformation(&asset.definition, &size, &first);
    assert(size == 12 * 3 * sizeof(float) && first);
    for (unsigned i = 0; i < 36; ++i) assert(deltas[i] == 0);
    root[1].vy += 500;
    child[1].vx -= 250;
    grandchild[1].vz += 1000;
    MgsGodotDeformationChanged(&asset.definition);
    deltas = MgsGodotDeformation(&asset.definition, &size, &second);
    assert(second > first);
    assert(deltas[3 + 1] == -0.5f && deltas[12 + 1] == -0.5f && deltas[24 + 1] == -0.5f);
    assert(deltas[15] == -0.25f && deltas[27 + 2] == -1.0f);
    MgsGodotTrackDeformation(&asset.definition);
    MgsGodotDeformation(&asset.definition, &size, &first);
    assert(first == second);
    root[1].vy -= 500;
    child[1].vx += 250;
    grandchild[1].vz -= 1000;
    MgsGodotDeformationChanged(&asset.definition);
    deltas = MgsGodotDeformation(&asset.definition, &size, &second);
    for (unsigned i = 0; i < 36; ++i) assert(deltas[i] == 0);
    for (int part = 0; part < 3; ++part) {
        if (part) { vertices[part][0].pad = part == 1 ? 1 : 0; indices[part][0] &= 0x7f; }
        MgsGodotCaptureVertexOwners(&asset.definition, part);
    }
    assert(!MgsGodotDeformation(&asset.definition, &size, &first) && !size && !first);
    {
        /* s15a d9e2.z: KMDs of one ZMD archive share vertex/index data that
         * LinkModelToParent rewrites, so the loader captures every KMD first. */
        struct { DG_DEF definition; DG_MDL parts[2]; } shared[2] = {0};
        SVECTOR shared_root[] = {{1, 2, 3, -1}, {4, 5, 6, -1}};
        SVECTOR shared_child[] = {{7, 8, 9, 1}, {10, 11, 12, -1}};
        unsigned char shared_indices[2][4] = {{0, 1, 0, 1}, {0, 1, 0, 1}};
        for (int kmd = 0; kmd < 2; ++kmd) {
            shared[kmd].definition.n_models = 2;
            shared[kmd].definition.n_x_models = 2;
            shared[kmd].parts[0] = (DG_MDL){.n_faces = 1, .n_verts = 2, .parent = -1, .extend = -1,
                .verts = shared_root, .vindices = shared_indices[0]};
            shared[kmd].parts[1] = (DG_MDL){.n_faces = 1, .n_verts = 2, .parent = 0, .extend = -1,
                .verts = shared_child, .vindices = shared_indices[1]};
            for (int part = 0; part < 2; ++part)
                MgsGodotCaptureVertexOwners(&shared[kmd].definition, part);
        }
        shared_child[0].pad = 52;
        shared_indices[1][0] |= 0x80;
        for (int kmd = 0; kmd < 2; ++kmd) {
            MgsGodotTrackDeformation(&shared[kmd].definition);
            shared_root[1].vy += 500;
            MgsGodotDeformationChanged(&shared[kmd].definition);
            deltas = MgsGodotDeformation(&shared[kmd].definition, &size, &first);
            assert(size == 8 * 3 * sizeof(float) && first);
            assert(deltas[3 + 1] == -0.5f && deltas[12 + 1] == -0.5f && deltas[5 * 3 + 1] == 0);
            shared_root[1].vy -= 500;
        }
    }
    puts("Native deformation preserves linked ownership, extension corners, restoration, model address reuse and shared ZMD data.");
    return 0;
}

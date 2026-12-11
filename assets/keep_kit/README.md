# Modular keep kit

Use the `.tscn` pieces in Godot for ready-made collision. Each has a matching untextured GLB in `meshes/`. In `source/models/keep_kit.blend`, switch to **Kit Parts** to edit the 11 source collections. **Example Layout** uses linked instances of those same collections.

## Snapping

Keep pivots at ground level and rotate in 90° increments. Full bays are 4 m center to center. A 2 m wall takes half a bay. The regular wall walk is 3.65 m above ground and the tower deck is 5.45 m above ground.

| Piece | Connections in local coordinates |
| --- | --- |
| `wall_4m`, `wall_gate`, `wall_landing` | Wall walk at X = −2 m and +2 m. Swap these pieces at the same transform. |
| `wall_2m` | Wall walk at X = −1 m and +1 m. |
| `wall_end` | Wall walk at X = −2 m. The +X end is capped. |
| `wall_corner` | Wall walk at +X and toward the interior axis, each 2 m from the pivot. |
| `tower_stair` | Wall walk at X = −2 m, tower deck at X = +2 m. |
| `tower_corner` | Tower deck at +X and toward the interior axis, each 2 m from the pivot. Use one tower stair at each opening. |
| `tower_end` | Tower deck at X = +2 m. |
| `courtyard_stair` | Move its pivot 1.25 m from the `wall_landing` pivot toward the interior and use the same rotation. The stair extends into the courtyard. |
| `buttress` | Place its pivot on the exterior wall face, 1.25 m from the straight wall center, and use the same rotation. |

The interior axis is **+Y** in Blender and **−Z** in Godot. **+X** agrees in both. The `keep_kit_demo.tscn` scene shows an off-center gate and a complete walkable loop. Open it in Godot and press F6 to run it.

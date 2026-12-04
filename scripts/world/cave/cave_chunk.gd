class_name CaveChunk
extends RefCounted
## One 12 m cube of the cave's distance field, filled and meshed on a worker thread.
## Samples are (N+2)^3: one extra layer each side so neighbouring chunks produce identical
## vertices along their shared faces (seamless surface nets).

var key := Vector3i.ZERO
var prims := PackedInt32Array()     # primitives touching this chunk
var seabed := false                 # includes the open seabed surface
var vals := PackedFloat32Array()    # distance field (negative = water / carved)
# Mesh output
var verts := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()
var faces := PackedVector3Array()   # triangle soup for collision
var has_surface := false
# Scene nodes (so a chunk can be re-meshed when a passage collapses)
var mi: MeshInstance3D
var cs: CollisionShape3D

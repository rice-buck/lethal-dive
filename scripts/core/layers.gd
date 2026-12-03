class_name Layers
extends RefCounted
## Physics layer bits. Names match [layer_names] in project.godot.

const WORLD := 1      # static level geometry, boat, bell walls
const PLAYER := 2     # player bodies
const ITEMS := 4      # scrap + equipment (pick-up-able)
const INTERACT := 8   # Interactable areas (levers, helm, merchant...)
const CREATURES := 16 # sharks and other monsters

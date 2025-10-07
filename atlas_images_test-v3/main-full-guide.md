# Godot 4.4 Atlas System — Complete Guide

A compact, copy-pasteable reference for everything we built: the `AtlasManager` singleton, lazy loading, manifest preloads, memory reporting, the **Atlas Browser** scene, and the optional **Atlas Sprites** editor plugin for drag-and-drop.

- - -

## 0) What you get

* **Data-driven atlases:** `image + json` per atlas, grouped by category folders.

* **Robust JSON parsing:** supports several shapes (simple arrays, TexturePacker-ish, your single-key format).

* **Fast region access:** cached `AtlasTexture` per sprite (`cat/atlas/name`).

* **Lazy loading:** parse JSON immediately; load pixel data only when used.

* **Manifests:** preload exactly the regions/atlases a level needs; unload cleanly later.

* **Live memory report:** see loaded atlases, region count, VRAM estimate.

* **Atlas Browser scene:** browse/preview sprites, search via regex, preload from a UI.

* **(Optional) Editor plugin:** exports every sprite as a `.tres` so you can drag into scenes like normal textures.

- - -

## 1) Install & Setup

1. **Singleton**\
   Save `AtlasManager.gd` at:\
   `res://singletons/AtlasManager.gd`\
   Autoload it as **AtlasManager** (Project → Project Settings → **AutoLoad**).

   > The script declares `class_name AtlasManagerClass` to avoid a name clash with the autoload node name `AtlasManager`.

2. **Root folder (default):** `res://atlas_images`\
   You can override in Project Settings → add key **`atlas/root_dir`** with a string path.

3. **Atlas Browser (optional UI):**

   * `res://tools/AtlasBrowser.tscn`

   * `res://tools/AtlasBrowser.gd`\
     Open the scene and hit Play.

4. **(Optional) Atlas Sprites plugin:**\
   Put the plugin we provided at `res://addons/atlas_sprites/`, enable it in **Project → Plugins**. Use **Project → Tools → Atlas Sprites › Rebuild .tres** to generate drag-and-dropable `AtlasTexture` resources.

- - -

## 2) Folder & Naming Convention

```
res://atlas_images/
  <CategoryA>/
    <atlas_name>.png|webp|svg|jpg|jpeg
    <atlas_name>.json
  <CategoryB>/
    ...
```

**The image base name must match the JSON base name.**\
If the JSON is missing, the atlas exposes a single fallback sprite named `"_full"` (full image).

**Examples**

```
res://atlas_images/Balls/texture_atlas.webp
res://atlas_images/Balls/texture_atlas.json
res://atlas_images/Slingshots/slingshots.webp
res://atlas_images/Slingshots/slingshots.json
```

- - -

## 3) JSON formats supported

All rects accept either `{x,y,w,h}` or `{left,top,width,height}`:

**A) Simple array**

```
[
  {"name":"ball_red","x":0,"y":0,"w":32,"h":32},
  {"name":"ball_blue","x":32,"y":0,"w":32,"h":32}
]
```

**B) Wrapped array**

```
{ "sprites": [
    {"name":"ball_red","x":0,"y":0,"w":32,"h":32}
  ],
  "meta": { "author": "me" }
}
```

**C) TexturePacker-ish**

```
{
  "frames": {
    "ball_red": { "frame": { "x":0,"y":0,"w":32,"h":32 } }
  },
  "meta": { "version": 1 }
}
```

**D) Your single-key array**

```
[
  { "Balls_image_set_1": {"x":20,"y":20,"w":75,"h":75} },
  { "Balls_image_set_2": {"x":100,"y":20,"w":75,"h":75} }
]
```

- - -

## 4) Boot & Rescan

```
# At game start (Boot/Autoload script)
AtlasManager.eager_load_textures = false   # lazy mode recommended
AtlasManager.load_all()                    # parse JSON (no pixel uploads yet)

# Later, after adding/replacing atlas files on disk:
AtlasManager.load_all(true)                # incremental refresh
```

**Signals (optional):**

```
AtlasManager.atlas_loaded.connect(func(cat, atl): print(cat, atl))
AtlasManager.sprite_registered.connect(func(cat, atl, name): print(cat, atl, name))
```

- - -

## 5) API Cheatsheet

```
# Discovery
AtlasManager.get_categories() -> PackedStringArray
AtlasManager.get_atlases(category: String) -> PackedStringArray
AtlasManager.get_sprite_names(category, atlas) -> PackedStringArray
AtlasManager.has_category(category) -> bool
AtlasManager.has_atlas(category, atlas) -> bool
AtlasManager.has_sprite(category, atlas, sprite) -> bool

# Data
AtlasManager.get_texture(category, atlas) -> Texture2D             # the raw atlas image
AtlasManager.get_region_rect(category, atlas, sprite) -> Rect2i    # rect in pixels

# Ready-to-use
AtlasManager.make_region_texture(category, atlas, sprite) -> Texture2D  # AtlasTexture (cached)
AtlasManager.make_sprite2d(category, atlas, sprite) -> Sprite2D
AtlasManager.make_spriteframes(category, atlas, names: PackedStringArray, fps:=12.0) -> SpriteFrames

# Search
AtlasManager.find_sprites(pattern: String, category:="", atlas:="") -> Array[Dictionary]

# Debug
AtlasManager.debug_print_tree() -> void
```

> `make_region_texture` caches the `AtlasTexture` internally; reuse it instead of recreating every frame.

- - -

## 6) Lazy Loading (what it does & how to use)

* When `eager_load_textures = false`, `load_all()` **parses JSON only**.

* Textures are loaded **on first use** (via `get_texture`/`make_region_texture`/fallback rect).

* You can **preload** textures per category/atlas:

```
AtlasManager.preload_category("UI")
AtlasManager.preload_atlas("Enemies", "boss_pack")

# Unload when leaving an area:
AtlasManager.unload_category("World2")
AtlasManager.unload_atlas("Enemies", "minion_pack")
```

- - -

## 7) Manifest Preload / Unload (level-friendly)

Preload exactly what a level needs, then unload it when leaving.

```
# Example: before entering Level_1
AtlasManager.preload_manifest("Level_1", [
  {"category":"Balls", "atlas":"texture_atlas"},                # preload ALL sprites from atlas
  {"category":"Slingshots", "atlas":"slingshots", "name":"A"}, # just one region
  {"category":"Slingshots", "atlas":"slingshots", "name":"B"}
])

# Use normally in gameplay:
$Sprite2D.texture = AtlasManager.make_region_texture("Balls","texture_atlas","Balls_image_set_1")

# Leaving Level_1:
AtlasManager.unload_manifest("Level_1", true) # true = also unload atlas textures unused by other manifests
```

Accepted keys per entry: `category`/`cat`, `atlas`, `name`/`sprite`.\
If `name` omitted or empty → preload **all** sprites in that atlas.

- - -

## 8) Memory Reporting

```
var report := AtlasManager.report_memory(false)
print("Loaded %d/%d atlases, regions cached %d, VRAM≈ %.2f MiB" % [
  report["atlases_loaded"], report["atlases_total"],
  report["region_cache_count"], report["approx_vram_mib"]
])

# Per category
for cat in report["per_category"].keys():
  var d: Dictionary = report["per_category"][cat]
  print("%s: %d/%d loaded" % [cat, d["atlases_loaded"], d["atlases_total"]])
```

The VRAM is an **RGBA8 estimate** (no mipmaps). Real usage varies with import/compression.

- - -

## 9) Atlas Browser (tools scene)

**Features**

* Left: category/atlas tree (click category → auto-selects first atlas)

* Middle: responsive thumbnail grid; regex search (`ball_.*`)

* Right: zoomable preview + rect info

* Buttons: **Reload**, **Manifest…** window, **Mem↺/Refresh** (live memory panel)

**Manifest window**

* Set _Level name_ (e.g., `Level_1`)

* Paste JSON array (same shape as `preload_manifest`)

* **Preload** / **Unload** populate the internal manifest & refresh memory panel

* “Use Current Atlas” fills a starter entry with the selected category/atlas

- - -

## 10) Editor Plugin: Drag-and-Drop Sprites (optional)

Enable **Atlas Sprites** plugin, then:

* **Project → Tools → Atlas Sprites › Rebuild .tres**\
  Generates `res://AtlasSprites/<Category>/<Atlas>/<sprite>.tres` for every region.

Now you can **drag** those `.tres` into the 2D viewport like any texture and Godot will create a `Sprite2D`. They still batch, because they reference the same underlying atlas texture.

- - -

## 11) Best Practices & Performance

* **Batching:** sprites from the **same atlas image** batch together (same texture RID/material).\
  Try to group on-screen sets into the same atlas (per level/theme/UI).

* **Atlas size:**\
  Mobile: **2048×2048**; Desktop/console: **4096×4096** (8192 exists but rarely needed).\
  Prefer several themed atlases over a single mega atlas.

* **Padding:** 2–4 px border around sprites to avoid bleeding (with filters/mipmaps).

* **Import settings:**\
  Pixel art → **Filter OFF**, mipmaps OFF.\
  Scaled art → **Filter ON**, mipmaps ON (costs a little VRAM).\
  WebP vs PNG: WebP shrinks **disk** size; VRAM depends on resolution, not source format (unless using GPU compression—test quality).

* **Lazy load wisely:** preload only the sets you’ll use soon; `unload_manifest(..., true)` after leaving.

* **Reuse textures:** call `make_region_texture` once per sprite and reuse references; don’t call in `_process()`.

- - -

## 12) Common Troubleshooting

* **“Unexpected ?”**: Godot 4 uses `A if cond else B` (no `?:`).

* **`Rect2i` cannot be null**: Return `Rect2i()` and test `rect.size != Vector2i.ZERO`.

* **`SpriteFrames.clear()`**: Use `clear_all()`, then `add_animation("default")`.

* **Tree API changes**: No `tree.expand_all()` (expand recursively); select via `TreeItem.select(0)`, not `tree.select`.

* **Autoload vs class\_name collision**: Keep autoload named `AtlasManager` and in the script use `class_name AtlasManagerClass` (or remove class\_name).

* **Warnings as errors**: give `Variant` an explicit type, e.g.

  ```
  var parsed: Variant = JSON.parse_string(txt)
  var md: Variant = item.get_metadata(0)
  ```

- - -

## 13) Mini Recipes

**Sprite2D in code**

```
var tex := AtlasManager.make_region_texture("Balls","texture_atlas","Balls_image_set_1")
$Sprite2D.texture = tex
```

**AnimatedSprite2D**

```
var frames := AtlasManager.make_spriteframes("Balls","texture_atlas",
    PackedStringArray(["frame_0","frame_1","frame_2"]), 10.0)
$AnimatedSprite2D.sprite_frames = frames
$AnimatedSprite2D.play("default")
```

**Fallback full image**

```
var tex := AtlasManager.make_region_texture("SomeCat","image_without_json","_full")
```

**Regex search**

```
for hit in AtlasManager.find_sprites(".*sling.*", "Slingshots"):
    print(hit.category, hit.atlas, hit.name)
```

- - -

## 14) FAQ

**Does WebP save VRAM?**\
Not directly. VRAM is roughly `width×height×4` (RGBA8). WebP reduces **disk** size and load times. Use GPU compression (ETC2/ASTC/BC) if you need real VRAM savings and can tolerate artifacts.

**Are `.tres` per sprite heavy?**\
No. Each is a tiny `AtlasTexture` pointing to the same atlas. They don’t duplicate pixels.

**Is JSON parsed every frame?**\
No. Only at `load_all()` / `load_all(true)`.

**Will many atlases kill performance?**\
Switching textures breaks batching. Keep sprites that render together in the same atlas where possible.
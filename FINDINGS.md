# Powah — upstream analysis (slice 1: Furnator, Energy Cell, Cable)

Ported from **Powah 6.2.10** (`Technici4n/Powah`, **LGPL-3.0-only**, `mods.toml`
`license="LGPLv3"`), tag `v6.2.10` = commit
`a5a8f25b5bafb58b694dc44ef0e4c0f14d9e4c11`. Jar provenance (exact ATM10 file,
hashes, fetch path): [`ports/_shared/carry-work/powah/SOURCE.md`](../../_shared/carry-work/powah/SOURCE.md).

Analysis only: behaviour, defaults, event flow and edge cases were read from the
public source; no Java was copied or translated. This is a clean-room Rust
rewrite.

## Files read

| Area | Files |
|---|---|
| blocks / tiers | `block/Blcks.java`, `block/Tier.java`, `block/Tiles.java`, `lib/block/Properties.java` |
| furnator | `block/furnator/FurnatorBlock.java`, `block/furnator/FurnatorTile.java` |
| energy cell | `block/energycell/EnergyCellBlock.java`, `block/energycell/EnergyCellTile.java` |
| cable | `block/cable/CableBlock.java`, `block/cable/CableTile.java`, `block/cable/CableNet.java` |
| machine core | `lib/block/AbstractEnergyStorage.java`, `lib/block/AbstractEnergyProvider.java`, `lib/block/AbstractTileEntity.java` |
| energy model | `lib/logistics/energy/Energy.java`, `lib/logistics/energy/SideConfig.java`, `lib/logistics/Transfer.java`, `lib/logistics/Redstone.java` |
| config | `config/v2/PowahConfig.java`, `config/v2/DefaultEnergies.java`, `config/v2/types/{GeneratorConfig,CableConfig,EnergyConfig}.java`, `config/v2/values/TieredEnergyValues.java` |
| content | `assets/powah/blockstates/{furnator,energy_cell,energy_cable}_starter.json`, `models/block/{furnator,energy_cell,cable,cable_multipart}.json`, `data/powah/recipe/crafting/*` |

## Tier numbering (STARTER tier, the one in this slice)

`DefaultEnergies` derives every value from two scalings; a tier's value is the
base scaling at that tier's index (0 = STARTER):

```
baseScaling     = 1, 4, 10, 40, 100, 400, 2000
baseSlowScaling = 1, 3, 5,  10,  20,  40,  100
activeProduction   = baseScaling * 20       -> 20, 80, 200, 800, 2000, 8000, 40000 FE/t
reactorProduction  = baseScaling * 250      -> 250, 1000, 2500, 10000, 25000, 100000, 500000
generatorCapacity  = activeProduction * 1000
generatorTransfer  = activeProduction * 4
batteryCapacity    = reactorProduction * 4000
batteryTransfer    = reactorProduction * 2 * 2
cableTransfer      = reactorProduction * 2
energyPerFuelTick  = 30                      (general.energy_per_fuel_tick)
```

STARTER (slice 1): **furnator** capacity **20,000 FE**, transfer **80 FE/t**
per side, generation **20 FE/t**; **energy cell** capacity **1,000,000 FE**,
transfer **1,000 FE/t** per side; **energy cable** transfer **500 FE/t**, no
storage. Full set of tiers for later slices: capacities 20k/80k/200k/800k/2M/8M/40M,
cell 1M/4M/10M/40M/100M/400M/2G, cable 500/2000/5000/20000/50000/200000/1M,
generation 20/80/200/800/2000/8000/40000.

## Behaviour

### Furnator (`FurnatorTile.postTick`)

1. **Refuel** only when the carbon buffer is *empty* and the block is not
   redstone-disabled (`checkRedstone()`, default `Redstone.IGNORE` = always on),
   and the input slot has an item whose `getBurnTime(RecipeType.SMELTING) > 0`:
   `carbon = burnTime * energy_per_fuel_tick` (30), then consume one item
   (`getCraftingRemainingItem` replaces it when the stack runs out — a lava
   bucket leaves a bucket). The slot is limited to 64. The buffer's room is
   **not** consulted: a full furnator still turns the next item into carbon and
   burns it later.
2. **Produce** only while carbon is non-empty **and the buffer has room**:
   `toProduce = min(space, min(generation, carbon))`; `energy += toProduce`,
   `carbon -= toProduce`, and carbon is zeroed when it reaches 0.
3. `burning` is a *client sync flag* (particles/sound), true on any tick that
   produced energy — **not** a block state; the model never changes.
4. `postTick` returns 10 when it charged an item or pushed energy out, −1
   otherwise; that is the ticker's reschedule hint, not gameplay.
5. The block has two slots: 0 for chargeable items (`Energy.chargeable`), 1 for
   fuel. `canInsert` allows fuel in 1 and chargeables in 0; everything may be
   taken out. `keepEnergy()` is true, so the block item carries the buffer.
6. Every tick it also pushes `min(transfer, stored)` into **each** side whose
   neighbour is an energy capability (`extractFromSides`), and charges the items
   in slots 0..1 (`chargeItems(1)`).

Consequence worth keeping: one coal (1600 ticks) gives `1600*30 = 48,000`
carbon, which at 20 FE/t lasts **2400 ticks** and yields **48,000 FE**; a full
buffer pauses production *without* draining carbon, so no fuel is wasted, and a
partly-charged buffer resumes from the same carbon.

### Energy Cell (`EnergyCellTile`)

- Pure storage: `AbstractEnergyStorage` with capacity 1,000,000 and transfer
  1,000 per side (STARTER). No generation; `postTick` only pushes to neighbours
  and charges items.
- All six sides `Transfer.ALL` by default (insert and extract), gated by
  `checkRedstone()` (default IGNORE).
- `keepEnergy() = !isCreative()`; a creative cell is a source (transfer type
  EXTRACT, never drains). Creative tier is out of this slice.
- Two item slots (charging), slot limit 1.

### Energy Cable (`CableTile`, `CableNet`)

- **No storage**: `getEnergyCapacity() = 0`, `keepStorable() = false`. Nothing is
  saved.
- `receiveEnergy(maxReceive, simulate, direction)` forwards the insertion into
  the **network** in one call: it walks the connected same-tier cables
  (round-robin start index, incremented per insertion), and for each cable's
  energy side (a neighbour that is not a cable and has an energy capability)
  pushes `min(remaining, cable.maxExtract)` into it, skipping the side the
  energy came from. The source only loses what an acceptor took.
- A side is an *energy side* when the neighbour is not a cable and
  `EnergyUtil.hasEnergy(...)` (i.e. exposes FE). It is recomputed on placement
  and on neighbour changes. **Different tiers never connect.**
- The six blockstate booleans are visual: they also include adjacent cables of
  the same tier.
- Block: `noCollission()`, hardness 2.0, resistance 20.0, metal sounds; shape is
  a 3.5-pixel core with 3-pixel arms.

### Blocks/items (content facts)

| id | class | hardness / resistance | states | notes |
|---|---|---|---|---|
| `powah:furnator_starter` | `AbstractGeneratorBlock` | 2.0 / 20.0, metal | `facing` (horizontal) | item stack size 1; block item is an `EnergyBlockItem` |
| `powah:energy_cell_starter` | `AbstractEnergyBlock` | 2.0 / 20.0, metal | none | item stack size 1, `EnergyCellItem` |
| `powah:energy_cable_starter` | `AbstractEnergyBlock` | 2.0 / 20.0, metal, no collision | `north,east,south,west,up,down` | item stacks to 1? (default) |

All three are in `#minecraft:mineable/pickaxe` + `#minecraft:needs_iron_tool`
(upstream's tool tags) and the loot is self-drop with `survives_explosion`.
Crafting recipes use `powah:capacitor_basic_tiny`, `powah:dielectric_casing`,
`powah:dielectric_paste` (later slices).

## Slice 5 — the Energizing Orb, the rods and the materials (read 2026-11-21)

Same clone, tag `v6.2.10` (commit `a5a8f25`). Files read:

| Area | Files |
|---|---|
| orb | `block/energizing/EnergizingOrbTile.java`, `EnergizingOrbBlock.java`, `EnergizingRecipe.java` |
| rods | `block/energizing/EnergizingRodTile.java`, `EnergizingRodBlock.java` |
| numbers | `config/v2/DefaultEnergies.java`, `config/v2/PowahConfig.java` (`energizing_range`, `energizing_rods`) |
| recipes | the jar's `data/powah/recipe/energizing/*.json` (six files in five materials) |
| blocks | `block/Blcks.java` (the orb, the rod tiers, the material blocks) |

**Orb (`EnergizingOrbTile`).** Seven slots (`inv.set(7)`), slot 0 the result and
1–6 the inputs, slot limit 1 on an input; `canInsert` only into an empty input
slot while slot 0 is empty, `canExtract` only slot 0. Any slot change
(`onSlotChanged`) zeroes the buffer and re-runs `checkRecipe`: the recipe manager
looks up a `powah:energizing` recipe for the six input slots, and the buffer's
capacity **and** transfer become that recipe's `getScaledEnergy()` (the JSON's
`energy`, × `general.energizing_energy_ratio`, default 1.0). `fillEnergy(amount)`
fills `min(empty, amount)` and, when full, clears the inventory, writes the
result into slot 0 and zeroes the buffer again. `EnergizingRecipe.matches` is a
bag match: each filled slot takes one ingredient in any order, and every
ingredient must be used — with a slot limit of 1, four blaze powder are four
slots, not one stack of four. Comparator output is the count of non-empty stacks.

**Rod (`EnergizingRodTile`).** An `AbstractEnergyStorage` on
`devices.energizing_rods`: capacity `energizingCapacity` = `baseScaling × 10,000`,
transfer `energizingTransfer` = `baseScaling × 100` (starter 10,000 FE / 100 FE/t,
nitro 20,000,000 / 200,000). A `Ticker(20)` is the warm-up: while the linked orb
`containRecipe()`s *and* the rod holds energy the counter walks up (and the ticker
**stays** at 20 — `ended()` is `ticks >= max`), so after 20 ticks the rod fills
`min(stored, transfer)` **every tick**, not once per 20. With no recipe or no
energy it walks back down. The fill is `this.energy.consume(orb.fillEnergy(fill))`:
the rod loses exactly what the orb took. The link is a saved `OrbPos`, set on
placement by scanning `energizing_range` (default 4, Chebyshev) for an orb, and
cleared by the orb's `onRemove`. Energy reaches a rod only on the face its
`facing` state names (`isEnergyPresent`).

**Blocks.** The orb and the rods are `Properties.metalNoSolid(2.0, 20.0)` (metal
sound, correct tool, no occlusion) with `facing` = all six directions, default
down; the material blocks are `Properties.metal(2.0, 20.0)` and stack to 64. The
rod's and the orb's items stack to 1.

**Recipes (jar).** steel 10,000 → 2 energized steel (`c:ingots/iron` +
`c:ingots/gold`); blazing 120,000 → 1 crystal, from four blaze powder *or* one
`c:rods/blaze`; niotic 300,000 (a diamond); spirited 1,000,000 (an emerald);
nitro 20,000,000 → 16 crystals (a nether star, two `c:storage_blocks/redstone`
and a blazing crystal block). The cell, capacitor and rod recipes the port now
carries all depend on these ids; the `c:` tags have no 26.3 equivalent, so each
is carried as the vanilla member it resolves to (see `notes.md`, slice 5).

**Gaps recorded, not claimed:** the orb's GUI/particles and its `keepEnergy`
behaviour on break, the rod's `keepEnergy` (the block item carries its buffer),
the wrench link, the side-config gate on a rod's energy face, and the client
renderers (`EnergizingOrbRenderer`, `EnergizingRodRenderer`).

## Slice 9 — the Energy Hopper, read 2026-11-23

Same clone, tag `v6.2.10` (commit `a5a8f25`). Files read:

| Area | Files |
|---|---|
| hopper | `block/hopper/EnergyHopperTile.java`, `EnergyHopperBlock.java` |
| machine core | `lib/block/AbstractEnergyStorage.java` (`chargeItems`), `lib/block/AbstractTickableTile.java` (`postTick`), `lib/block/AbstractBlock.java` (`Facing.ALL`, placement) |
| item charging | `util/ChargeUtil.java` (`chargeItemsInContainer`, `transferSlotList`) |
| numbers | `config/v2/PowahConfig.java` (`devices.hoppers`), `config/v2/DefaultEnergies.java`, `block/Blcks.java` |

**Behaviour extracted.**

- `devices.hoppers = new ChargingConfig(batteryCapacity(), batteryTransfer(), chargingTransfer())`:
  the tier's capacity and per-face transfer are the **cell** row (starter 1,000,000 FE / 1,000 FE a
  side), and `chargingTransfer` is the cable's `baseScaling × 500` — **500 FE a tick at starter**.
- `postTick` reads `state.facing`, takes `level.getBlockEntity(pos.relative(side))`, and when it is a
  `Container` runs `ChargeUtil.chargeItemsInContainer(container, charging_rates.get(variant),
  energy.getStored())` and then `energy.consume(extracted)`. It has **no `extractFromSides`**: a
  hopper never pushes.
- `chargeItemsInContainer` is one pass over `0..containerSize`; an empty slot is skipped, and each
  stack's `Capabilities.EnergyStorage.ITEM.receiveEnergy(min(rate, total - charged))` — a stone (no
  handler) is asked for nothing.
- `keepEnergy()` is true and `getSlotLimit(0)`/`canInsert`/`canExtract` are false: the block has
  **no slots of its own** (its GUI is empty) and its item carries the buffer.
- `getTransferType()` is `AbstractEnergyBlock`'s default `Transfer.ALL`: the buffer takes and gives
  its transfer on every face.
- `Blcks.ENERGY_HOPPER` is `Properties.metalNoSolid(2.0, 20.0)` with `Facing.ALL` (six values,
  default `north`), `Tier.getNormalVariants()` (seven tiers), stack 1.

## Slice 1 boundary

Implemented: the starter **Furnator** (fuel → FE), the starter **Energy Cell**
(storage) and the starter **Energy Cable** (FE between adjacent block entities).

Gaps (recorded, not claimed): the other tiers and the creative cell; the
Magmator/Thermo/Solar/Reactors; Ender Cells/Gates; Energizing Orb/Rods;
Discharger/Hopper/Player Transmitter; item charging (`item_energy_buffer`) and
energy-carrying block items; side-config GUI and redstone modes (defaults only);
the furnator GUI; particles/sound; the cable **network** (the port moves energy
one cable hop, so a chain of cables does not relay); cable connection states
beyond the content tag; comparator output; worldgen (uraninite, dry ice).

**Closed since (each in its own section of `notes.md`):** the other six tiers of the furnator, cell
and cable, and the discharger and hopper ladders (slices 4, 6, 8, 9); the Energizing Orb and its
rods (slice 5); item charging and the `keepEnergy` payload (slice 7); the cable network (slice 3);
the **Solar** panel ladder (slice 10); the **Ender Cell and Ender Gate** channel family (slice 11).
**Still open:** the creative cell, the Magmator and Thermo Generator (a mod block entity fluid tank
the pin cannot fill), the reactors (`blocked(uraninite-worldgen)`), the player transmitter, side
config, redstone modes, the GUIs, particles, worldgen.

## Slice 10 — the Solar Panel, read 2026-11-23

Same clone, tag `v6.2.10` (commit `a5a8f25`). Files read:

| Area | Files |
|---|---|
| panel | `block/solar/SolarTile.java`, `SolarBlock.java` |
| numbers | `config/v2/PowahConfig.java` (`generators.solar_panels`), `config/v2/DefaultEnergies.java` (`passiveProduction`) |
| sky reads | `util/Misc.java` (`canBlockSeeSky`) |
| core | `lib/block/AbstractEnergyProvider.java` (`extractFromSides`, `isEnergyPresent`), `lib/block/AbstractEnergyBlock.java`, `lib/logistics/energy/Energy.java` (`produce`, `isFull`) |
| blocks | `block/Blcks.java` (`SOLAR_PANEL`, `Properties.metal`, `Tier.getNormalVariants`) |
| recipes | the jar's `data/powah/recipe/crafting/solar_panel_*.json` and `photoelectric_pane.json` |

**Behaviour extracted.**

- `postTick` first charges its one slot and pushes to its energy sides, then — while the buffer is
  not full — makes `min(generation, room)` when `(canSeeSky || hasLensOfEnder)` and the dimension
  has sky light and `getSkyDarken() < 4`. A closed sky or night makes nothing; a full buffer pauses
  it without side effects.
- `canSeeSky` is `Misc.canBlockSeeSky(world, pos.above())` — the **block above** the panel, because
  `SolarBlock.propagatesSkylightDown` is false, so the panel's own position never has full sky
  light. It is refreshed every 40 ticks (`ticks % 40 == 0`) while no Lens of Ender is fitted.
- `isEnergyPresent(side)` is `Direction.DOWN` only: the panel gives FE on its bottom face, and no
  other; its buffer is an `AbstractEnergyProvider` (never takes a fill).
- `keepEnergy()` is true; one slot (`inv.add(1)`, slot limit 1, chargeables only).
- The block is `Properties.metal(2.0, 20.0)`, a `SimpleWaterloggedBlock` with a 1-pixel shape and
  four horizontal booleans whose `true` means "no panel of the same tier attached" (the frame).
- The Lens of Ender is the sky bypass; it is not crafted (a config-gated right-click on an
  enderman with a photoelectric pane) and lives in the panel's GUI upgrade slot.

## Slice 11 — the Ender Cell and the Ender Gate, read 2026-11-23

Same clone, tag `v6.2.10` (commit `a5a8f25`). Files read:

| Area | Files |
|---|---|
| the blocks | `block/ender/AbstractEnderTile.java`, `EnderCellTile.java`, `EnderCellBlock.java`, `EnderGateTile.java`, `EnderGateBlock.java` |
| the network | `block/ender/EnderNetwork.java` (the shared `Energy` per owner and channel, a `SavedData`), `util/math/RangedInt.java` |
| the config | `config/v2/types/EnderConfig.java` (capacity 0, transfer row), `config/v2/values/TieredChannelValues.java` (1/2/3/5/7/9/12), `PowahConfig.EnergyDevices.ender_cells`/`ender_gates` |
| the extender | `api/energy/endernetwork/IEnderExtender.java`, `item/EnergyCellItem.java`, `item/BatteryItem.java` |
| the core | `lib/block/AbstractEnergyStorage.java` (`chargeItems`, `extractFromSides`, `keepEnergy`), `lib/block/AbstractEnergyBlock.java`, `util/ChargeUtil.java` |
| the channel packet | `network/packet/SetChannelPacket.java` |
| the content | the jar's `assets/powah/{blockstates,models,textures}/…ender…`, `data/powah/recipe/crafting/ender_*`, `data/powah/recipe/energizing/ender_core.json`, the guide book's `storage_transfer/ender_{cell,gate}.md` |
| blocks | `block/Blcks.java` (`ENDER_CELL`/`ENDER_GATE`), `block/Tiles.java` |

**Behaviour extracted.**

- `EnderConfig(transfer_rates, channels)`: `getCapacity` is **0** and `getTransfer` is the row's —
  a cell takes `batteryTransfer()` (`baseScaling * 1,000`), a gate `cableTransfer()`
  (`baseScaling * 500`), so a cell moves exactly twice what a gate of the same tier does.
- The buffer is one shared `Energy` per (owner UUID, channel) in `EnderNetwork`, a `SavedData`
  named `powah_network` on the overworld: `AbstractEnderTile.getEnergy()` returns that object with
  the tier's transfer set on it, so **every block on a channel is the same storage** — a fill into
  one is a fill into all, and breaking one loses nothing.
- `keepEnergy()` is false (no override anywhere in the cell/gate path): nothing is written to the
  block item, because there is nothing in the tile to write — the FE is the network's.
- A **cell** (`isExtender()` true) takes an `IEnderExtender` in slot 0: an energy cell item's
  capacity joins the channel and the item's own charge joins its stored value (`onSlotChanged`),
  and the item is consumed. A **gate** (`isExtender()` false) refuses slot 0, so it cannot grow the
  network — the guide says exactly that.
- A gate's `isEnergyPresent(side)` is **its `facing` side only**: it answers, pushes and survives
  against the block on that one face, and `getExternalStorage` returns null on the other five.
- Both run `postTick` = `chargeItems(1, 3)` (slots 1 and 2) then `extractFromSides`; the channel
  index is saved in a `RangedInt(12)` and set by `SetChannelPacket`, and `getMaxChannels()` is the
  tier's count, which only gates the GUI's buttons.
- Blocks: seven normal tiers of `Properties.metalNoSolid(2.0, 20.0)`; the gate adds
  `noCollission()`, `Facing.ALL` and a 4x4x0.5-pixel plate shape per face.

## Slice 7 — the item-energy family (`keepEnergy`, `chargeItems`), read 2026-11-22

Same clone, tag `v6.2.10` (commit `a5a8f25`). Files read:

| Area | Files |
|---|---|
| the carried buffer | `lib/block/AbstractEnergyStorage.java` (`keepEnergy`, `writeStorable`/`readStorable`, `chargeItems`), `lib/block/AbstractTileEntity.java` (`storeToStack`, `onPlaced`, `onRemoved`, `keepStorable`, `keepInventory`), `lib/block/AbstractBlock.java` (`playerDestroy`, `getCloneItemStack`) |
| the item's own energy | `lib/item/EnergyBlockItem.java`, `lib/item/IEnergyContainingItem.java`, `lib/item/EnergyItem.java`, `lib/logistics/energy/Energy.java` (`Energy.Item`, `chargeable`, `get`), `components/PowahComponents.java` (`ENERGY_STORED`, `STORED_BLOCK_ENTITY_STATE`) |
| who keeps energy | `block/furnator/FurnatorTile.java`, `block/energycell/EnergyCellTile.java`, `block/energizing/EnergizingRodTile.java`, `block/*/…Tile.java` (`keepEnergy` overrides) |
| the charge slots | `block/furnator/FurnatorTile.java` (`getSlotLimit`, `canInsert`, `canExtract`, `postTick`), `block/energycell/EnergyCellTile.java` (same), `util/ChargeUtil.java` |
| the transfer types | `lib/block/AbstractEnergyBlock.java` (`isChargeable`, `getTransferType`), `lib/block/AbstractEnergyProvider.java`, `block/cable/CableBlock.java` |

**Behaviour extracted.**

- `keepEnergy()` is true for the furnator, the energy cell (`!isCreative`) and the energizing rod;
  the orb's and the cable's are false. `writeStorable` writes the buffer **only** then, and
  `storeToStack` attaches that compound to the block item as `STORED_BLOCK_ENTITY_STATE`;
  `onPlaced` reads it back. The drop is `playerDestroy`'s `storeToStack(new ItemStack(this))`, not
  the loot table, and `keepInventory()` is false for these machines, so `Items` never travels.
- Every `EnergyBlockItem` is an energy item whose value lives in a **different** component,
  `ENERGY_STORED` — and placement never reads that one, so a machine item charged in a slot gives the
  machine it becomes nothing. The port keeps one store (`minecraft:block_entity_data`) and records
  the fix.
- The furnator has two slots (0 chargeables, 1 fuel) and charges one; a cell has two, all
  chargeable, and charges both. `chargeItems` takes `min(transfer, budget left, the item's own room)`
  per slot with one budget for the pass, and debits the buffer by exactly what the item took.
- A furnator's transfer type is `EXTRACT` (its own item only gives, so `isChargeable` is false); a
  cell's and a rod's are `ALL`.

## Slice 12 — the Player Transmitter, the Binding Card and the aerial pearl (2026-11-23)

Read from tag `v6.2.10` (commit `a5a8f25`): `block/transmitter/PlayerTransmitterBlock.java`,
`PlayerTransmitterTile.java`, `item/BindingCardItem.java`, `item/AerialPearlItem.java`,
`components/BoundPlayer.java`, `components/PowahComponents.java`, `lib/block/AbstractEnergyStorage.java`,
`util/ChargeUtil.java`, `util/Player.java`, `config/v2/PowahConfig.java`, `config/v2/DefaultEnergies.java`,
`block/Blcks.java`, `item/Itms.java`, and the guide book's `player_transmitter.md`, `binding_card.md`,
`aerial_pearl.md`.

| Fact | Where |
|---|---|
| `devices.player_transmitters = new ChargingConfig(batteryCapacity(), batteryTransfer(), chargingTransfer())` — the cell's storage row and `cableTransfer` as the charging rate | `config/v2/PowahConfig.java:114` |
| `postTick`: `checkRedstone()`, the card in `inv.getFirst()`, `card.getPlayer`, `isMultiDim \|\| same dimension`, `ChargeUtil.chargeItemsInPlayerInv(player, charging, stored)`, `energy.consume` | `PlayerTransmitterTile.java:47-63` |
| `chargeItemsInPlayerInv` = `transferSlotList` over `Player.invStacks` (36 main + 4 armour + 1 off hand) | `util/ChargeUtil.java:27`, `util/Player.java:48` |
| `getSlotLimit(0) = 1`, `canInsert` = a card with `BOUND_PLAYER`, `keepEnergy()` true | `PlayerTransmitterTile.java:65-79` |
| The block: `metalNoSolid(2.0, 20.0)`, a `top` state, a second decorative block above, the tile only at the bottom | `block/Blcks.java:52`, `PlayerTransmitterBlock.java` |
| `BindingCardItem.use` writes `BOUND_PLAYER` (`{gameProfileId: [I;4], name}`); the EnderMan upgrade makes `binding_card_dim` | `item/BindingCardItem.java:52-72`, `components/BoundPlayer.java` |
| `AerialPearlItem` on a Zombie/Husk/ZombieVillager gives a `player_aerial_pearl` and kills it | `item/AerialPearlItem.java:23-45` |
| `itms`: `BINDING_CARD` stacks to 1, the other three stack to 64 | `item/Itms.java:36-45` |

Behaviour extracted and reproduced: the buffer and the seven rows (the same numbers the hopper's
`ChargingConfig` has); the 41-slot pass out of the transmitter's own buffer at `chargingTransfer`,
one `min(rate, budget, room)` step a slot; the card test (a card with no bound player charges
nothing); the same-level test; `keepEnergy`; the recipe chain (`blank_card` from two horizontal
rods, the card from a blank card + redstone + rotten flesh, the starter transmitter's `p` from an
aerial pearl on a zombie, each tier from the one below).

## Slice 22 — the Magmator, read 2026-12-11

Same clone, tag `v6.2.10` (commit `a5a8f25`). Files read:

| Area | Files |
|---|---|
| magmator | `block/magmator/MagmatorTile.java`, `MagmatorBlock.java` |
| fuel API | `api/PowahAPI.java` (`getMagmaticFluidEnergyProduced`), `api/MagmatorFuelValue.java`, the jar's `data/powah/data_maps/fluid/magmator_fuel.json` |
| numbers | `config/v2/PowahConfig.java` (`generators.magmators`) |
| core | `lib/block/AbstractEnergyProvider.java` (the buffer and its faces), `lib/logistics/fluid/Tank.java` via `ITankHolder` |
| content | the jar's `magmator_<tier>.json` recipes/blockstates/models (raw carry) |

**Behaviour extracted.**

- `generators.magmators = new GeneratorConfig(generatorCapacity(), generatorTransfer(),
  activeProduction())` — the furnators' exact row: starter 20,000 FE / 80 a side at
  20 FE/t, up to nitro 40,000,000 FE / 160,000 a side at 40,000 FE/t.
- The tank (`MagmatorTile` constructor): capacity `Util.bucketAmount() * 4` = 4,000 mB,
  validator `PowahAPI.getMagmaticFluidEnergyProduced(fluid) != 0`. The jar's data map names
  one entry, `#c:lava` -> `energy_produced: 10,000` (FE per 100 mB drained).
- `postTick`, behind `checkRedstone()`: when the transient `buffer` is empty and the tank
  is not, drain `min(amount, 100)` mB and *set* the buffer to
  `drained * energyProduced / 100`. Then produce `min(generation, buffer)` only when the
  FE buffer's room covers the whole step (`energy.getEmpty() >= min`); a full buffer
  pauses production without touching the buffer. `chargeItems(1)` and
  `extractFromSides` run outside the gate. One slot (`inv.add(1)`, limit 1, chargeables
  only); `keepEnergy()` and `keepFluid()` are both true.
- The block (`MagmatorBlock.useItemOn`): when the tile is a magmator,
  `FluidUtil.interactWithFluidHandler(player, hand, tank)` — a lava bucket fills, an
  empty bucket drains — and `SUCCESS` when it moved fluid.
- The buffer `Energy` field is not in `writeSync` (only `energy_buffer` and `burning`
  are): a reload loses a mid-burn buffer while the tank (synced by the tank holder)
  survives. Slice 22 saves it under its own key instead — the recorded deviation.

## Slice 23 — the Thermo Generator, read 2026-12-11

Same clone, tag `v6.2.10` (commit `a5a8f25`). Files read:

| Area | Files |
|---|---|
| thermo | `block/thermo/ThermoTile.java`, `ThermoBlock.java` |
| heat/coolant API | `api/PowahAPI.java` (`getCoolant`, `getHeatSource(Block/Fluid/BlockState)`), the jar's `data/powah/data_maps/fluid/fluid_coolant.json`, `data_maps/fluid/heat_source.json`, `data_maps/block/heat_source.json` |
| numbers | `config/v2/PowahConfig.java` (`generators.thermo_generators`) |
| core | `lib/block/AbstractEnergyProvider.java`, `lib/logistics/energy/Energy.java` (`produce`, `isFull`), `lib/block/AbstractEnergyBlock.java` (`FACING`) |
| content | the jar's `thermo_generator_<tier>.json` recipes/blockstates/models, `thermoelectric_plate` |

**Behaviour extracted.**

- `generators.thermo_generators = new GeneratorConfig(generatorCapacity(),
  generatorTransfer(), passiveProduction())` — the solar panels' row verbatim:
  starter 20,000 FE / 80 a side at 20 FE/t (the passive row, *not* the furnator's
  active row), basic 60 FE/t … nitro 2,000 FE/t and 40,000,000 FE.
- The tank (`ThermoTile` constructor): capacity `Util.bucketAmount() * 4` = 4,000 mB,
  validator `PowahAPI.getCoolant(fluid).isPresent()`. The jar's coolant map names one
  entry, `#c:water` -> `temperature: 0`.
- Heat: `PowahAPI.getHeatSource(BlockState)` is `max(block heat, fluid heat *
  amount / AMOUNT_FULL)`. The jar's heat maps name: fluid `#c:lava` -> 1000; block
  `minecraft:magma_block` -> 800, `powah:blazing_crystal_block` -> 2800. Nothing else.
- `postTick`, behind `checkRedstone()` and `!tank.isEmpty()` with a coolant present:
  `heatRatio = heat/1000`, `coolantRatio = max(1, -temperature/2)`,
  `generating = (int)(heatRatio * coolantRatio * getGeneration())`,
  `energy.produce(generating)` (stores what fits), and on ticks with
  `gameTime % 40 == 0` drain 1 mB. A full buffer (`energy.isFull()`) or heat 0 reads
  `generating 0`; a non-coolant fluid reads 0; an empty tank never rewrites the
  field, so a stale figure stands. `getGeneration()` is the passive row above.
  One charge slot (`inv.add(1)`, `chargeItems(1)`); `keepEnergy()` and `keepFluid()`
  both true; `generating` is saved (`writeSync`'s `generating` long).
- The block (`ThermoBlock.useItemOn`): `FluidUtil.interactWithFluidHandler(player,
  hand, tank)` before the container — a water bucket fills, an empty bucket drains.

Both maps are finite single-/two-entry tables over vanilla ids, so all of it carries
as the pure rule's tables (the slice-22 precedent): gate verdict **carryable**, no
`blocked(thermo-data-maps)`.

## Slice 24 — the uraninite ores (worldgen data), read 2026-12-11

From the jar (`Powah-6.2.10.jar`) and upstream tag `v6.2.10` (`a5a8f25`):

- Six ore blocks, three grades × two hosts (`block/Blcks.java:64-75`):
  stone-host `Properties.rock(h, 8.0)` — poor `uraninite_ore_poor` 3.0, regular
  `uraninite_ore` 3.2, dense `uraninite_ore_dense` 4.0; deepslate-host
  `Properties.deepslate()` 4.5/3.0 for all three grades. All
  `requiresCorrectToolForDrops`, all `DropExperienceBlock(ConstantInt.of(0))`.
  `Properties` is `lib/block/Properties.java` (rock: STONE map colour/sound,
  BASEDRUM; deepslate: DEEPSLATE map colour/sound).
- Configured features (`worldgen/configured_feature/*.json`, all
  `minecraft:ore`, discard 0.0): poor size 5, regular size 4, dense size 3;
  targets `minecraft:stone_ore_replaceables` → the stone block,
  `minecraft:deepslate_ore_replaceables` → the deepslate block.
- Placed features: poor count 8, uniform above_bottom 0 .. absolute 64;
  regular count 6, above_bottom 0 .. absolute 20; dense count 3,
  above_bottom 0 .. absolute 0. All `count → in_square → height_range →
  biome`.
- Biome modifiers (`neoforge/biome_modifier/*.json`): all three grades
  `neoforge:add_features`, biomes `#minecraft:is_overworld`, step
  `underground_ores`.
- Loot (`loot_table/blocks/*uraninite_ore*.json`): silk-touch alternative
  drops the ore block; otherwise `powah:uraninite_raw` at set_count
  1 (poor) / 2 (regular) / 4 (dense) with fortune `ore_drops` and
  explosion decay.
- Tags: jar `minecraft:mineable/pickaxe` lists all six ores (+ the storage
  block); `minecraft:needs_iron_tool` is `#c:ores/uraninite`; `c:ores/
  uraninite{,_regular,_poor,_dense}`, `c:ores_in_ground/{stone,deepslate}`
  (block + item) and `c:raw_materials/uraninite` (the raw item).
- Items (`item/Itms.java:74-77`): `powah:uraninite_raw` and `powah:uraninite`
  are plain `UraniniteItem`s (default 64 stack). Smelting/blasting
  (`recipe/smelting/uraninite_from_raw{,_blasting}.json`): raw → uraninite,
  200/100 ticks, 0.7 XP. Energizing (`recipe/energizing/uraninite_from_*.json`):
  poor ore → 3 @ 25,000 FE; regular ore → 5 @ 50,000; dense ore → 10 @ 100,000;
  raw → 2 @ 2,000; uranium ingot → 1 @ 30,000 (conditioned on
  `c:ingots/uranium` non-empty upstream — empty in this world, so that row is
  not carried).
- Not in this slice: `powah:uraninite_block` (`Blcks.java:63`, metal 2.0/20.0,
  9↔1 with uraninite) and the dry-ice worldgen pair.

Gate verdict at pin 11cd443 (measured before coding): **carryable as data** —
configured features load from the 26.3 `worldgen/feature/` path in the
no-`config`-wrapper shape, placed features and `neoforge:add_features`
biome modifiers apply to vanilla biomes, and `minecraft:ore` decodes (pin
tests `configured_features_load_from_the_26_3_path`,
`biome_modifiers_place_mod_features_in_vanilla_biomes`,
`content_root_generates_a_biome_modifier_ore`; oritech 0.2.22 in-game
precedent). No `blocked(uraninite-worldgen)` remains for the ore data.

## Slice 25 — the Reactor, read 2026-12-11

Same clone, tag `v6.2.10` (commit `a5a8f25`). Files read:

| Area | Files |
|---|---|
| reactor | `block/reactor/ReactorTile.java`, `ReactorBlock.java`, `Builder.java`, `ReactorPartTile.java`, `inventory/ReactorContainer.java`, `item/ReactorItem.java` (via `ReactorBlock`) |
| numbers | `config/v2/PowahConfig.java` (`generators.reactors`), `config/v2/DefaultEnergies.java` (`reactorProduction`/`reactorCapacity`/`reactorTransfer`) |
| maps | the jar's `data_maps/item/reactor_fuel.json`, `data_maps/item/solid_coolant.json`, `data_maps/fluid/fluid_coolant.json` (slice 23's) |
| core | `util/Ticker.java`, `lib/block/AbstractEnergyProvider.java` (EXTRACT), `lib/block/AbstractEnergyStorage.java` (`keepEnergy()` default false), `lib/block/AbstractTickableTile.java` (`ticks` counter) |
| content | the jar's `reactor_<tier>` recipes/blockstates/models/loot, `block/Blcks.java:50-52` |

**Behaviour extracted.**

- `generators.reactors = GeneratorConfig(reactorCapacity(), reactorTransfer(),
  reactorProduction())`: generation 250…500,000 FE/t nominal (baseScaling ×250),
  capacity ×1000 (250,000…500,000,000), transfer ×4/side (1,000…2,000,000).
- **Multiblock** (`Builder`): the placed core (`core=true`) queues the other 35
  positions of the 3×4×3 box (x±1, y 0..3, z±1 around the core), shuffled, and
  places one part (`core=false`, a `ReactorPartTile`) every 5 ticks where the
  target `canBeReplaced()`; an obstruction demolishes everything (one stack of
  placed + queued + core at the core position). Built parts forward energy,
  item and fluid capabilities to the core; the extractor parts are the four
  horizontal neighbours at core level and the block three above the core.
  Breaking any part (or the core) demolishes the whole volume the same way.
- `postTick` returns until built, then: `chargeItems(1)` (slot 0), and behind
  `checkRedstone() && generate` the four processes, then production, then the
  extractor push (`min(transfer, stored)` to the block 2 out horizontally, 4 up,
  1 down, per extractable face). Five slots, limit 64: 0 chargeable, 1 fuel
  (map only), 2 carbon (burnable without crafting remainder), 3 redstone (dust
  `setAll(18)`, block `setAll(162)`), 4 solid coolant (map only).
- **Fuel** (jar `reactor_fuel.json`: `powah:uraninite` → 100 ticks @700° — the
  map's only entry): adds 100 whenever the slot offers one and
  `fuel.isEmpty() || fuel + 100 <= 1000` (max 1000), setting `baseTemp`.
- **Carbon/redstone/solid**: carbon loads `setAll(burnTime)` (temp 180) and
  drains 1/tick while generating; redstone loads 18/162 (temp 120, set whenever
  the ticker is found empty) and drains 1 per 40 entity ticks while generating;
  solid coolant loads its map amount (temp = map temperature, accepted only
  amount>0 && temp<2) and drains 1 per 40 entity ticks only while generating
  **with the fluid tank non-empty**.
- **Temperature**: target `min(base+carbon+redstone, 1000)`, divided by
  `|−coolantTemp + solidTemp| + 1` when the tank holds fluid (water 0° alone
  divides by 1; packed ice −8° by 9; dry ice −32° by 33); rises 1/tick, falls
  1 per 5 (tank empty) / 3 (solid empty) / 1 (both aboard) entity ticks.
- **Production** (`calcProduction`): `(1 − calc) · (fuel/1000) · generation /
  d / d1`, truncated to long, where `calc = temp/1000 · 0.49 · (redstone?1.4:1)`,
  `d = 1.2` with carbon empty, `d1 = 1.4` with redstone empty. **Consumption**
  (`calcConsumption`, applied before production, gated on the previous tick's
  `running`): `(1 + ordinal·0.25) · calc` fuel-ticks. The nominal generation
  row is therefore a ceiling the temperature and fuel levels scale down —
  a starter on one uraninite makes 14 FE on its first producing tick and
  ~5,017 FE over its life, not 250/tick.
- **Tank**: 1,000 mB, coolant-map validator (water), `keepFluid()` false;
  bucket interaction on the core only when built (parts delegate to the core).
  `keepEnergy()` is `AbstractEnergyStorage`'s default false — `ReactorTile`
  overrides neither: a broken reactor's item carries neither FE nor coolant,
  and demolish refunds blocks, not contents.
- **Recipes**: starter `ulu/lcl/ulu` ×4 (uraninite corners, tiny capacitors on
  edges, casing centre); tiers `rlr/lul/rlr` ×4 (previous reactor corners,
  tier capacitor edges, uraninite centre). **No reactor recipe names
  `powah:uraninite_block`** — the storage block stays uncarried (recorded
  verdict at the slice's gate).

Gate verdicts at pin 11cd443 are in `notes.md` → "Slice 25": builder via
`LevelRef::set_block` from the core tick, core/part by template `lit`,
tank/container/energy declarations as slices 22/23; part capability
forwarding and core-break demolish recorded `blocked(...)` with the core's
own push/validation carrying the observable behaviour instead.

## Slice 28 — the uraninite storage block, read 2026-12-11

Jar `Powah-6.2.10.jar` (sha256 `0e604a73…`), tag `v6.2.10` (`a5a8f25`).

- Registration (`block/Blcks.java:63`): `URANINITE = DR.register(
  "uraninite_block", () -> new Block(Properties.metal(2.0f, 20.0f)))` — a
  plain `Block`, the crystal blocks' row (`Blcks.java:59-62`).
- `lib/block/Properties.java:36-42`: `metal(h, r)` = METAL map colour,
  METAL sound type, `strength(hardness, resistance)`,
  `requiresCorrectToolForDrops()`.
- Data: blockstate (single variant to `powah:block/uraninite_block`),
  block model `cube_all` with texture `powah:block/uraninite_block`, item
  model parented on the block model, loot table dropping the block itself
  under `minecraft:survives_explosion`.
- Recipes (both **shapeless**, `recipe/crafting/`): `uraninite_block.json`
  = nine `powah:uraninite` ingredients to 1 block;
  `uraninite.json` = one `powah:uraninite_block` ingredient to 9
  uraninite. Both have `advancement/recipes/misc/crafting/` unlock
  advancements keyed on the counterpart item.
- Tags: `c:storage_blocks/uraninite` in both `data/c/tags/block/` and
  `data/c/tags/item/` with the single value `powah:uraninite_block`;
  `data/minecraft/tags/block/mineable/pickaxe.json` names the block;
  `data/minecraft/tags/block/needs_iron_tool.json` is the single reference
  `#c:ores/uraninite`, which resolves to the six ore blocks only (the
  storage block is not a member) — kept as-is, the crystal blocks'
  shipped shape.
- Lang: `block.powah.uraninite_block` = "Block Of Uraninite".
- `textures/block/raw_uraninite_block.png` ships in the jar with no
  blockstate, model, item, recipe, loot or registration anywhere
  (upstream sources searched: zero references) — an orphan texture, not
  carried.
- No behaviour code: no block-entity, menu, tick or use hook names the
  block; the reactor fuel map names only the `powah:uraninite` item.

Carried in slice 28 (`tools/carry_slice28.py`): everything above except
the orphan texture, byte-for-byte from the raw carry, plus the authored
block declaration on the crystal row (template `minecraft:stone`,
hardness 2.0, resistance 20.0, `minecraft:iron_block` sounds,
`requires_tool`).

## Slice 29 — dry ice, read 2026-12-12

Jar `Powah-6.2.10.jar` (sha256 `0e604a73…`), tag `v6.2.10` (`a5a8f25`).

- Registration (`block/Blcks.java:76`): `DRY_ICE = DR.register("dry_ice",
  () -> new Block(Properties.rock(2.0f, 8.0f)))` — a plain `Block`;
  `lib/block/Properties.java:11-17`: `rock` = STONE map colour, STONE
  sound, `strength(hardness, resistance)`, `requiresCorrectToolForDrops`.
- Data: blockstate (single variant), `cube_all` block model, item model
  parented on the block model, loot dropping the block itself under
  `minecraft:survives_explosion`.
- Worldgen (`world/gen/Features.java:34,36,45,54,65,107-108`): configured
  feature `minecraft:ore` size 17 with both targets (stone and deepslate
  `tag_match`) writing `powah:dry_ice`; placed feature 9 veins, height
  uniform above_bottom 0..absolute 64; biome modifier
  `neoforge:add_features` onto `#powah:has_dry_ice` at
  `underground_ores`. The jar's `has_dry_ice` tag is
  `[#c:icy, #forge:is_cold/overworld]`, both `required: false`.
- Tags: `c:ices/dry` (block and item) names the block; the jar's
  `minecraft:mineable/pickaxe` list names it too; `needs_iron_tool` does
  not.
- Energizing (`data/RecipeProvider.java:1910`): **two** `c:ices/blue`
  slots (not one ice block) at 10,000 FE to one dry ice. The reactor's
  solid-coolant map row `(712, -32)` for dry ice was already carried
  (`PowahDataMapProvider.java:44`).
- Lang: `block.powah.dry_ice` = "Dry Ice", already in this package.

Carried in slice 29 (`tools/carry_slice29.py`): blockstate/models/item
definition/texture, loot, placed feature, biome modifier and the
`ices/dry` tags byte-for-byte from the raw carry; authored on the
slice-24 route — the block declaration (rock 2.0/8.0 on the
`minecraft:stone` template), the configured feature in the 26.3
`worldgen/feature/` shape, and the `has_dry_ice` biome tag expanded to
the vanilla freezing-temperature biomes (neither `#c:icy` nor
`#forge:is_cold/overworld` exists in the prepared 26.3 bundle); plus the
twelfth runtime energizing row (two `minecraft:blue_ice` slots, the
`c:ices/blue` resolution).

## Slice 30 — charged snowball, read 2026-12-12

Jar `Powah-6.2.10.jar` (sha256 `0e604a73…`), tag `v6.2.10` (`a5a8f25`).

- Registration (`item/Itms.java:72-73`): `CHARGED_SNOWBALL` is a
  `ChargedSnowballItem` with `stacksTo(16)`; the creative tab accepts
  it (`item/CreativeTabs.java:55`).
- Use (`item/ChargedSnowballItem.java:22-36`): shrink 1 unless
  instabuild; snowball-throw sound at 0.5 with pitch
  `0.4 / (random * 0.4 + 0.8)`; server-side, spawn the entity at the
  player with `shootFromRotation(pitch, yaw, 0.0, 1.5, 1.0)`, award
  the used stat.
- Entity (`entity/Entities.java:13-15`,
  `entity/ChargedSnowballEntity.java:18-53`): `ThrowableItemProjectile`
  typed `powah:charged_snowball`, MISC, sized 0.25/0.25, update
  interval 10, tracking range 64; drawn by `ThrownItemRenderer`.
  `onHit`: an entity hit takes `damageSources().thrown(this, owner)`
  for `entity instanceof Blaze ? 3 : 0` — vanilla's own
  `Snowball.onHitEntity` rule copied; on the server a lightning bolt
  is summoned at `Vec3.atBottomCenterOf(blockPosition())` with the
  owner player as cause; then broadcast event 3 and discard.
- Energizing (`data/RecipeProvider.java:1908-1909` +
  `recipe/energizing/charged_snowball.json`): one
  `minecraft:snowball` -> 1 charged snowball at 500,000 FE.
- Data: `item/generated` model, animated texture
  (`charged_snowball.png.mcmeta`, frame_time 2); lang entry already
  carried by this package.

Carried in slice 30 (`tools/carry_slice30.py`): model, 26.3 item
definition, texture and mcmeta byte-for-byte from the raw carry;
authored — the item declaration (snowball template, explicit
`max_stack_size: 16`), the thrown entity-type declaration (snowball
template, `damage: 0` so the blaze-only 3 stays the impact hook's),
the creative-tab entry, runtime energizing row 13, and the
`projectile_impact` answer (hurt the blaze for 3 as `minecraft:thrown`,
strike real lightning at the impact block's bottom centre on every
hit). Noted for later slices: `energizing/uraninite_from_uranium.json`
(one `c:ingots/uranium` -> 1 uraninite at 30,000 FE, present only when
that tag is non-empty) has no 26.3 member to resolve to.

## Slice 31 — the crystal storage blocks, read 2026-12-12

Jar `Powah-6.2.10.jar` (sha256 `0e604a73…`), tag `v6.2.10` (`a5a8f25`).

- Registration (`block/Blcks.java:58-62`): `energized_steel_block`,
  `blazing_crystal_block`, `niotic_crystal_block`,
  `spirited_crystal_block` and `nitro_crystal_block` are all plain
  `new Block(Properties.metal(2.0f, 20.0f))`; `uraninite_block` at :63
  is the same row. `lib/block/Properties.java:36-42` (`metal`): METAL
  map colour, METAL sound, strength (hardness, resistance),
  `requiresCorrectToolForDrops`.
- Recipes (`data/RecipeProvider.java:1356-1422`): each block is
  **shapeless** — nine of its material item (`steel_energized`,
  `crystal_blazing`, `crystal_niotic`, `crystal_spirited`,
  `crystal_nitro`) craft one block, and one block crafts back to nine.
- Data per block: one-variant blockstate, `cube_all` block model,
  item model, texture (nitro's animated), a drop-itself loot table
  under `survives_explosion`, and both recipe advancements.
- Tags (`data/TagsProvider.java:56-57,73-80`): every Powah block joins
  `minecraft:mineable/pickaxe`; `needs_iron_tool` is `#c:ores/uraninite`
  (the six ore blocks) only; `c:storage_blocks/*` names only
  `uraninite_block` — the crystal blocks carry no storage tag.
- `energizing/uraninite_from_uranium.json`
  (`data/RecipeProvider.java:1935-1937`, `data/ITags.java:61`): one
  `#c:ingots/uranium` -> 1 uraninite at 30,000 FE, gated on the tag
  being non-empty. At 26.3 that tag has no members (no `c:` namespace
  and no uranium item in the prepared bundle, none registered by this
  package), so the row is `blocked(c:ingots/uranium)`.

Carried in slice 31 (`tools/carry_slice31.py`): the four blocks'
blockstates/models/item definitions/textures (nitro's mcmeta included),
loot tables, both shapeless recipes and advancements per block,
byte-for-byte from the raw carry; authored declarations on the slice-28
metal row, pickaxe membership and creative-tab entries. Slice 5 had
already carried `blazing_crystal_block` the same way, so the crystal
compression family is now complete.

## Slice 32 — the Lens of Ender, read 2026-12-12

Jar `Powah-6.2.10.jar` (sha256 `0e604a73…`), tag `v6.2.10` (`a5a8f25`).

- Registration (`item/Itms.java:46-47`): `LENS_OF_ENDER` is a plain
  `new Item.Properties()` item (64-stack default, no `stacksTo`). The jar
  carries its `item/generated` model and texture; the lang entry was
  already in this package. **No recipe names the lens** (0 recipe files;
  the JEI/guide entries say it comes from a photoelectric pane used on an
  enderman or endermite).
- Acquisition (`item/PhotoelectricPaneItem.java:16-31`): with config
  `general.lens_of_ender` (default true), a pane used on a target whose
  class is exactly `EnderMan` or `Endermite` shrinks one pane unless
  creative, gives one lens, plays the enderman-death sound and removes
  the target `KILLED` — server-side. This slice gates that surface
  expressible (`ItemPart::item_interact_mob`, the aerial-pearl precedent)
  but does not port it.
- Install (`item/LensOfEnderItem.java:21-36`): `onItemUseFirst`, server
  side; a clicked `SolarTile` without a lens gets
  `setHasLensOfEnder(true)`, the held stack shrinks one unless creative,
  and the result is `SUCCESS`. An already-fitted panel or any other
  block falls through and consumes nothing.
- Flag (`block/solar/SolarTile.java:22,24,36-46,96-103`): the sync
  compound key `has_lens_of_ender`, a boolean defaulting false. Slot 0
  stays the charge slot (`inv.add(1)`, `:28`); there is no lens slot or
  GUI (correcting slice 10's coverage row).
- Generation (`SolarTile.java:55-66`): while no lens is fitted the sky
  rechecks every 40 ticks; production needs `(canSeeSky ||
  hasLensOfEnder) && hasSkyLight && getSkyDarken() < 4`, room-capped.
- Removal (`SolarTile.java:72-80`): on block change, a fitted panel pops
  one lens item at its own position.

Carried in slice 32 (`tools/carry_slice32.py`): the model, 26.3 item
definition and texture byte-for-byte, an authored plain-item declaration
on the photoelectric-pane row, and the creative-tab entry; the saved
`has_lens_of_ender` flag (int 0/1, the port's convention) read by the
solar tick and the readout; the install click on `use_item_on_block`
(spending one unless creative, `may_use_item_at`-gated); and the lens
drop on `block_drops` (deviation: break-drops route only, where upstream
pops on any removal).

## Slice 33 — the pane to lens acquisition, read 2026-12-13

- Registration (`item/Itms.java:48-49`): `photoelectric_pane` is a plain
  `PhotoelectricPaneItem(new Item.Properties())` — 64-stack, already
  carried since slice 10 (`minecraft:stick` template declaration, jar
  model/texture/26.3 definition byte-for-byte).
- Recipe (jar `data/powah/recipe/crafting/photoelectric_pane.json`):
  shaped `dld/lpl/dld` — dielectric paste / lapis lazuli /
  `#c:glass_panes` — giving x1. Already carried with 26.3's
  `minecraft:glass_pane` member for the tag.
- Interaction (`item/PhotoelectricPaneItem.java:16-39`, the method at
  22–38): exact-class target (`EnderMan`/`Endermite`) under config
  `general.lens_of_ender` (default true, `PowahConfig.java:54`);
  server-side: shrink the held pane unless creative, give one lens,
  play `ENDERMAN_DEATH` (0.5F, 1.0F), remove `KILLED`, answer
  `SUCCESS`; anything else falls through to `super`.

Carried in slice 33: `PanePart` on the pane item (the slice-12
`PearlPart` shape: kind-string target test, `give_stack`,
`remove(Killed)`, spend-unless-creative) and the pure
`runtime::pane_lens` rule. Deviations stated in notes.md: the config
ships at its default-on value (a config file setting it false is not
read, the port-wide convention) and the death sound is not played (no
sound calls in this port).

## Slice 34 — the dimensional binding card (0.2.34)

- Registration (`item/Itms.java:42-45`): `binding_card` and `binding_card_dim` are two
  registrations of one class, `BindingCardItem(Properties().stacksTo(1), isMultiDim)` —
  `false` for the plain card, `true` for the dim card. `isMultiDim(stack)` returns the
  constructor flag (`item/BindingCardItem.java:92-94`): item identity, not a stack component.
- Conversion (`item/BindingCardItem.java:36-54`, `interactLivingEntity`): under
  `general.dimensional_binding_card` (default true, `PowahConfig.java:52`), the plain card
  (`this == Itms.BINDING_CARD.get()`) used on a target whose class is exactly `EnderMan` or
  `Endermite` becomes the dim card, server-side only: a fresh `binding_card_dim` stack with
  `BOUND_PLAYER` copied from the used stack (`copyFrom` — an unbound card copies nothing),
  `setItemInHand` replaces the whole held stack (no shrink, no creative test), the death
  sound plays, the target is removed `KILLED`, and the answer is `SUCCESS` on both sides.
  The dim card itself falls through to `super`.
- Bind (`item/BindingCardItem.java:57-71`, `use`): shared by both items (one class). Unbound
  takes the clicking player's UUID and display name into `BOUND_PLAYER`; bound to another
  player answers `FAIL` with a chat line; bound to self answers `PASS`.
- Transmitter (`block/transmitter/PlayerTransmitterTile.java:31-48`): the card in slot 0 is
  any `BindingCardItem`; `getPlayer` resolves the bound player through
  `level.getServer().getPlayerList().getPlayer(uuid)` (`util/Player.java:19-21`, server-wide);
  the charge runs iff `card.isMultiDim(stack) || player.level().dimensionType().equals(world.dimensionType())`,
  spending `ChargeUtil.chargeItemsInPlayerInv` at the tier's charging rate out of the buffer.
- No recipe for `binding_card_dim` exists in the jar (0 recipe files name it; the JEI lang
  entry `jei.powah.binding_card_dim` and the guide say it comes from using a binding card on
  an enderman/endermite). Jar assets: `models/item/binding_card_dim.json` (item/generated plus
  a `powah:bound` override to the bound variant), `textures/item/binding_card_dim.png` (453 B).

Carried in slice 34: the `binding_card_dim` item (slice-12 plain-card row), `CardPart`'s
conversion on the plain card (client answers SUCCESS without converting, upstream's own
shape — a server-only `None` would let the click fall through to `use` and bind the converted
card in the same click, measured in game), `DimCardPart` carrying the shared `use` bind on
the dim card, the pure rules `runtime::dim_card_conversion` and `runtime::card_reaches_player`,
and the transmitter's widened card test (dim bypasses the same-level test). Deviations stated
in notes.md: the config ships at its default-on value (a config file setting it false is not
read, the port-wide convention), the death sound is not played (no sound calls in this port),
and the `powah:bound` model variant is not carried (slice 12 deviation 5).

## Slice 35 — the bound look (`powah:bound` item model property)

- Predicate (`client/ItemModelProperties.java:13-20`): `ItemProperties.register` for both
  `BINDING_CARD` and `BINDING_CARD_DIM` under `Powah.id("bound")`; the answer is 1.0 exactly
  when `stack.has(PowahComponents.BOUND_PLAYER)`, else 0.0 — a presence test on the component,
  never a decode of its value.
- Models (jar): `assets/powah/models/item/binding_card.json` and `binding_card_dim.json` carry
  `overrides: [{predicate: {powah:bound: 1.00}, model: powah:item/binding_card_bound |
  binding_card_dim_bound}]`; the bound variants are plain `item/generated` on
  `textures/item/binding_card_bound.png` (320 B) / `binding_card_dim_bound.png` (441 B).
  Pixel diff (16x16 jar textures): bound swaps only the centre gem — plain card 14 px
  red->green, dim card 9 px — the rest of each card is byte-identical.
- 26.3 upgrade in this port: both card item definitions are `minecraft:condition` on
  `powah:bound` (bound model on_true, plain on_false); the pin resolves a non-vanilla
  condition property per stack (`ConditionProperty::Custom`) through the
  `item_model_property` hook, answered here from the raw `powah:bound_player` patch
  presence on the drawn stack snapshot.
- Measured pin trap (slice 35 probes): the typed component read
  (`stack.get(&BoundPlayerComponent)`) answers nothing on the client render snapshot —
  a bound card kept the red gem in hand and GUI alike — while the raw patch-presence
  read switches both models. The server-side typed read (transmitter charging) is
  unaffected and unchanged.

## Slice 36 — the no-binding chat line (`chat.powah.no.binding`)

- Emit path (`item/BindingCardItem.java:57-71`, `use`, shared by both card items — one
  class, the `isMultiDim` flag is item identity only): unbound (`:59-64`) writes
  `BOUND_PLAYER = BoundPlayer(playerIn.getUUID(), playerIn.getDisplayName().getString())`
  and answers `SUCCESS`; bound to another player (`:65-66`,
  `!playerIn.getUUID().equals(boundPlayer.gameProfileId())`) calls
  `playerIn.displayClientMessage(Component.translatable("chat.powah.no.binding",
  boundPlayer.name()).withStyle(ChatFormatting.DARK_RED), true)` and returns `FAIL`
  with the same stack holder — the component is kept verbatim (nothing is written,
  cleared or rebound), and the interpolation is the bound player's stored `name`, not
  the actor's. Bound to the actor themself (`:70`) falls through to `PASS`.
  `displayClientMessage(component, true)`: the second argument is the action-bar
  overlay, so the line shows over the hotbar, not in the chat history.
- Lang (jar `assets/powah/lang/en_us.json`): `chat.powah.no.binding` =
  `This Card is already bound to %s!`.
- 26.3 upgrade in this port: `runtime::card_use(has_bound_player, bound_to_actor)`
  (Bind / RefuseOtherPlayer / PassBoundSelf) beside `bound_look`; the shared
  `bind_unbound_card` glue compares the decoded component's UUID with
  `UseItemEvent.player`, and on the other-player branch sends
  `Text::translate("chat.powah.no.binding", [literal(bound.name)])` styled
  `dark_red` through `PlayerRef::action_bar` (the pin's overlay=true
  `SystemChat`) and answers `InteractionResult::Fail`. `ctl messages` reads the
  live overlay back as its `.actionbar` field (pin
  `crates/horizon-client/src/game/runtime/agent/mod.rs:918-929`), which the leg
  polls while the overlay lives.

## Slice 37 — the binding-card hover tooltip (`appendHoverText`)

- Emit path (`item/BindingCardItem.java:82-90`): `boundPlayer =
  stack.get(PowahComponents.BOUND_PLAYER)`; null (`:84-85`) adds
  `Component.translatable("info.powah.click.to.bind").withStyle(DARK_GRAY)`;
  otherwise (`:86-88`) adds `Component.translatable("info.lollipop.owner",
  ChatFormatting.YELLOW + boundPlayer.name()).withStyle(GRAY)`. The name is the
  component's stored name (written at bind time, `:61-63`), not a lookup of the
  viewing player, so the line reads verbatim for any bound player, self
  included. One class serves both card items (`Itms.java:42-45`:
  `BINDING_CARD` with `isMultiDim=false`, `BINDING_CARD_DIM` with `true`), and
  `appendHoverText` never reads `isMultiDim`, so the branches are identical for
  plain and dimensional cards.
- Lang (jar): `info.powah.click.to.bind` = `Right click to bind.`
  (`assets/powah/lang/en_us.json`); `info.lollipop.owner` = `Owner: %s`
  (`assets/lollipop/lang/en_us.json` — the lollipop library's own lang file,
  not carried by this port before slice 37).
- 26.3 upgrade in this port: `runtime::card_tooltip(has_bound_player)`
  (Unbound / Bound) beside `card_use`; both card Parts answer the pin's
  `ItemPart::tooltip` collect hook (the `appendHoverText` position,
  `TooltipEvent { stack, lines }`) through one shared `append_card_tooltip`:
  translated unbound key styled `dark_gray`, translated owner key styled
  `gray` with a yellow-styled literal name argument, tuple colour `u32::MAX`
  (the text's own). The name read (`bound_player_client`) is the typed
  component read with the raw component-patch decode as fallback, per the
  slice-35 measurement that the typed read answers nothing on a client
  snapshot. No ctl reply carries tooltip text, so the leg proves wording by
  read-opened hover screenshots over parsed slot geometry (the pocketstorage
  phase-M oracle), with a tooltip-box pixel differential against a plain
  diamond.

## Slice 38 — the uranium energizing row (`uraninite_from_uranium`)

- Recipe (`data/RecipeProvider.java:1935-1937`):
  `output.withConditions(new NotCondition(new TagEmptyCondition(ITags.Items.URANIUM_INGOTS))).accept(Powah.id("energizing/uraninite_from_uranium"), new EnergizingRecipe(Itms.URANINITE.toStack(), 30000, List.of(Ingredient.of(ITags.Items.URANIUM_INGOTS))), null)`
  — one `c:ingots/uranium` ingot at 30,000 FE into one `powah:uraninite`,
  the row existing only while the tag is non-empty. The generated jar JSON
  (`Powah-6.2.10.jar`, sha256 `0e604a73...`):
  `data/powah/recipe/energizing/uraninite_from_uranium.json` lines 12
  (energy 30000), 13-16 (the tag ingredient), 18-21 (result x1
  `powah:uraninite`), 2-10 (the not-tag-empty condition). The tag key is
  `ITags.java:61` (`URANIUM_INGOTS = tag("ingots/uranium")`, `c:` namespace
  via the Items `tag` helper).
- 26.3 upgrade in this port: the tag row is not a concrete member list
  (the slice-5 convention cannot name a foreign tag's members), so the
  glue asks the game's merged tag service (`Tags::is_in_tag` through
  `host.tags()`) per orb input and the pure rule `uranium_energizing`
  decides — one filled slot answered in-tag matches, anything else (no
  membership, wrong ingot, two slots, empty orb) refuses, and an
  unavailable tag table matches nothing. Membership is re-asked every
  tick and every readout, so no cache invalidation (the `tags_updated`
  hook) is needed.
- Co-install loading, measured: `--dev-mod` never selects a native
  package as content (`crates/horizon-mod-package/src/selection.rs:46`
  requires `!package.is_native()`), so the sibling package proves beside
  this one only as a second compiled native mod in one launcher build
  (`native-build` accepts a folder of packages). The sibling's own tag
  file (`data/c/tags/item/ingots/uranium.json`:
  `{"values":["mekanism:ingot_uranium"]}`) is byte-identical in its tree
  and its delivered package.

## Slice 39 — dry-ice worldgen tag completion (`has_dry_ice`)

- The jar pair is already carried (slice 29): configured ore feature
  (`Features.java:54`, size 17, both hosts `powah:dry_ice`), placed
  feature (`Features.java:65`, 9 veins, uniform above_bottom 0..64),
  biome modifier (`Features.java:107-108`, `neoforge:add_features` onto
  `#powah:has_dry_ice`, `underground_ores`), block `Blcks.java:76`
  rock 2.0/8.0. Jar JSONs re-read in `Powah-6.2.10.jar`
  (`worldgen/configured_feature/dry_ice.json`,
  `worldgen/placed_feature/dry_ice.json`,
  `neoforge/biome_modifier/dry_ice.json`).
- The tag the jar ships (`tags/worldgen/biome/has_dry_ice.json`) is
  `[#c:icy, #forge:is_cold/overworld]`, both `required: false`. In
  NeoForge 1.21.1: `c:icy` = frozen_peaks + ice_spikes;
  `forge:is_cold/overworld` renamed `c:is_cold/overworld` = 20 biomes
  (cold_ocean, deep_cold_ocean, deep_frozen_ocean, frozen_ocean,
  frozen_peaks, frozen_river, grove, ice_spikes, jagged_peaks,
  old_growth_pine_taiga, old_growth_spruce_taiga, snowy_beach,
  snowy_plains, snowy_slopes, snowy_taiga, stony_shore, taiga,
  windswept_forest, windswept_gravelly_hills, windswept_hills) — the
  neoforged/NeoForge#1372 additions (old-growth spruce taiga, the three
  windswept biomes, stony shore) included. Union = 20 (c:icy subset).
- 26.3 upgrade in this port: neither `c:` nor `forge:` biome tags exist
  in the prepared bundle (only the `minecraft` namespace), so the tag
  ships as the authored expansion. Slice 29 expanded to the eight
  freezing-temperature biomes; slice 39 completes it to the full union
  (generator list `ICY_BIOMES` in `tools/carry_slice29.py`, pinned by
  `has_dry_ice_names_the_jars_full_cold_biome_union`).
- Measured pin behaviour (probes kept in evidence): the pin's modifier
  resolution discriminates by tag (pure plains chunk reads 0 dry ice),
  but biomes interleave at quart resolution, so a locate-point 5x5 scan
  cannot prove generation in the located biome — slice 29's frozen-river
  count stands, but membership proofs need a quart-verified pure chunk.

## Slice 40 — the c:tools/wrench compat tag

- Jar tag (`Powah-6.2.10.jar`, sha256 `0e604a73...`):
  `data/c/tags/item/tools/wrench.json`, 40 B, sha256
  `ce48e085c264943defaedf01a843389945944e3de403518ecf18c4324c270e7a`:
  pretty-printed `{"values": ["powah:wrench"]}`, no trailing newline.
  The raw carry copy is byte-identical. The item tag is the only
  `c:tools/*` file the jar ships (no block form).
- Absence this session: no `data/c/tags/item/tools/` in the tree and no
  `tools/wrench` entry in the delivered 0.2.39 zip; the `powah:wrench`
  item itself was already carried (slice 19).
- 26.3 upgrade in this port: carried byte-for-byte (generator
  `tools/carry_slice40.py`), the same `c:` shape as `c:ices/dry`
  (slice 29). Pinned by `wrench_tag_names_powah_wrench`; proven in game
  by `execute if items entity @s weapon.mainhand #c:tools/wrench`
  answering `Test passed. Count: 1` with the wrench held and
  `Test failed` with a stick held (pin `condition_items` +
  `run_conditional_terminal` pass_count translations).
- Census this session, for slice 41: the jar also ships `c:` parent
  and vanilla-member tags absent from this package — item `c:ices`
  (parents `#c:ices/ice|packed|blue|dry`), `c:ices/ice|packed|blue`
  (`minecraft:ice|packed_ice|blue_ice`), `c:ores` (parent of the four
  uraninite tags), `c:storage_blocks` + `c:storage_blocks/quartz`,
  `c:ingots` (`powah:steel_energized`), `c:raw_materials` (parent),
  `c:gems` (four crystals), and block forms of `c:ices`, `c:ores`,
  `c:storage_blocks`.

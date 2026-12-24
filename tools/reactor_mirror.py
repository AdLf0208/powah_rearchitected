#!/usr/bin/env python3
"""Replay the jar's reactor tick over a snapshot window (slice 25 harness).

    python3 reactor_mirror.py '<info line>' <dt_ticks> <tank_nonempty 0|1> <coolant_temp>

Prints `end_energy end_fuel_milli`. The simulation mirrors `ReactorTile`'s
process order tick-for-tick (fuel, carbon, redstone, temperature, produce)
from the state the snapshot's `/powah info` line printed, with the starter
tier's numbers (generation 250, capacity 250000, ordinal 0). Slot offers
come from the snapshot's own slot fields: a full fuel slot is spent from
exactly as `processFuel` spends it; carbon/redstone/solid slots are empty
in the windows this harness runs (their loads are asserted separately).
"""
import re
import sys


def field(line: str, pattern: str) -> str:
    m = re.search(pattern, line)
    if not m:
        raise SystemExit(f"mirror: no field {pattern!r} in {line!r}")
    return m.group(1)


class Ticker:
    def __init__(self, ticks: float, max_ticks: float):
        self.t = float(ticks)
        self.mx = float(max_ticks)

    def empty(self) -> bool:
        return self.t <= 0

    def add(self, v: float) -> None:
        self.t = min(max(0.0, self.t + v), self.mx)

    def onward(self) -> None:
        if self.t < self.mx:
            self.t += 1

    def back(self, v=None) -> None:
        if self.t > 0:
            self.t -= 1.0 if v is None else min(self.t, v)

    def setall(self, v: float) -> None:
        self.mx = float(v)
        self.t = float(v)

    def setmax(self, v: float) -> None:
        self.mx = float(v)


def main() -> None:
    line, dt, tank_s, coolant_s = sys.argv[1], int(sys.argv[2]), sys.argv[3], int(sys.argv[4])
    tank = tank_s == "1"
    coolant = coolant_s
    energy = int(field(line, r": (\d+)/250000 FE"))
    fuel = Ticker(int(field(line, r"fuel (\d+)/")) / 1000, int(field(line, r"fuel \d+/(\d+)")) / 1000)
    temp = Ticker(
        int(field(line, r"temp (\d+)/")) / 1000, int(field(line, r"temp \d+/(\d+),")) / 1000
    )
    carbon_m = re.search(r"carbon (\d+)/(\d+),", line)
    carbon = Ticker(int(carbon_m.group(1)) / 1000, int(carbon_m.group(2)) / 1000)
    red_m = re.search(r"redstone (\d+)/(\d+),", line)
    red = Ticker(int(red_m.group(1)) / 1000, int(red_m.group(2)) / 1000)
    solid_m = re.search(r"solid (\d+)/(\d+)/(-?\d+),", line)
    solid = Ticker(int(solid_m.group(1)) / 1000, int(solid_m.group(2)) / 1000)
    solid_temp = int(solid_m.group(3))
    base_temp = int(field(line, r"btemp (-?\d+),"))
    carbon_temp = int(field(line, r"ctemp (-?\d+),"))
    redstone_temp = int(field(line, r"rtemp (-?\d+),"))
    running = field(line, r"running (true|false),") == "true"
    eticks = int(field(line, r"eticks (\d+),"))
    fuel_m = re.search(r"fuelitem (?:powah:uraninite x(\d+)|empty),", line)
    slot_fuel = int(fuel_m.group(1)) if fuel_m and fuel_m.group(1) else 0
    # The windows run with carbon, redstone and solid slots already loaded
    # or empty; a still-full slot would be spent from by the same rules:
    carbon_m2 = re.search(r"carbonitem (?:minecraft:coal x(\d+)|empty),", line)
    slot_carbon = int(carbon_m2.group(1)) if carbon_m2 and carbon_m2.group(1) else 0
    red_m2 = re.search(r"redstoneitem (?:minecraft:redstone(?:_block)? x(\d+)|empty),", line)
    slot_red = int(red_m2.group(1)) if red_m2 and red_m2.group(1) else 0
    red_kind = "block" if "redstone_block" in line else "dust"
    solid_map = {
        "powah:dry_ice": (712, -32),
        "minecraft:blue_ice": (568, -17),
        "minecraft:packed_ice": (192, -8),
        "minecraft:ice": (48, -5),
        "minecraft:snow_block": (48, -3),
        "minecraft:snowball": (12, -3),
    }
    solid_m2 = re.search(r"soliditem (\S+) x(\d+),", line)
    slot_solid = solid_map.get(solid_m2.group(1)) if solid_m2 else None
    slot_solid_n = int(solid_m2.group(2)) if solid_m2 else 0

    generation, capacity = 250, 250_000
    for _ in range(dt):
        generating = energy < capacity and not fuel.empty()
        # processFuel
        if slot_fuel > 0 and (fuel.empty() or fuel.t + 100 <= fuel.mx):
            fuel.add(100)
            base_temp = 700
            slot_fuel -= 1
        if fuel.empty():
            base_temp = 0
        # processCarbon
        if carbon.empty() and slot_carbon > 0:
            carbon.setall(1600)
            carbon_temp = 180
            slot_carbon -= 1
        if not carbon.empty():
            if generating:
                carbon.back()
                if carbon.empty():
                    carbon.setmax(0)
        else:
            carbon_temp = 0
        # processRedstone
        if red.empty():
            if slot_red > 0:
                red.setall(162 if red_kind == "block" else 18)
                redstone_temp = 120
                slot_red -= 1
        if not red.empty():
            if generating and eticks % 40 == 0:
                red.back()
                if red.empty():
                    red.setmax(0)
        else:
            redstone_temp = 0
        # processTemperature
        if solid.empty() and slot_solid is not None and slot_solid_n > 0:
            amt, tp = slot_solid
            if amt > 0 and tp < 2:
                solid.setall(amt)
                solid_temp = tp
                slot_solid_n -= 1
        if not solid.empty():
            if tank and generating and eticks % 40 == 0:
                solid.back()
                if solid.empty():
                    solid.setmax(0)
        else:
            solid_temp = 0
        target = min(base_temp + carbon_temp + redstone_temp, temp.mx)
        if tank:
            target /= abs(-coolant + solid_temp) + 1
        if temp.t < target:
            temp.onward()
        period = 5 if not tank else (3 if solid.empty() else 1)
        if eticks % period == 0 and temp.t > target:
            temp.back()
        # produce
        if generating:
            d0 = 1.0 if red.empty() else 1.4
            calc = (temp.t / 1000 * 0.98 / 2.0) * d0
            fuel.back((1.0 + 0 * 0.25) * calc if running else 0.0)
            d = 1.2 if carbon.empty() else 1.0
            d1 = 1.4 if red.empty() else 1.0
            made = int((1.0 - calc) * (fuel.t / 1000) * generation / d / d1)
            energy += min(capacity - energy, max(0, made))
        running = generating
        eticks += 1
    print(f"{energy} {round(fuel.t * 1000)}")


if __name__ == "__main__":
    main()

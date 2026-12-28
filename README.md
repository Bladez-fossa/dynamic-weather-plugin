# Dynamic Weather Plugin for Godot 4

A lightweight, precipitation‑driven dynamic weather system that adds realistic clouds,
rain, snow, thunder, lightning, and fog to your 3D Godot projects.

![Screenshot](screenshots/preview.png)

## Features

- **7 procedurally generated cloud types** – cumulonimbus, nimbostratus, stratus, stratocumulus, cumulus, altocumulus and cirrus
- **Rain & snow particle systems** – fully automatic, follow the player, intensity blends smoothly
- **Thunder & lightning** – audio and visual flashes triggered during heavy storms
- **Dynamic fog overlay** – reduces visibility during heavy precipitation
- **Day/night cycle** – clouds and fog darken at night, respond to the sun direction
- **Automatic setup** – all nodes find their dependencies without manual wiring
- **Customisable** – every visual parameter exposed in the Inspector with tooltips

## Installation

1. Download or clone this repository.
2. Copy the `addons/Dynamic Weather` folder into your Godot project’s `addons/` directory.
3. Open your project in Godot 4.6 (or later).
4. Go to **Project → Project Settings → Plugins** and enable **Dynamic Weather Plugin**.
5. Drag the `weather_system.tscn` scene (inside `addons/Dynamic Weather/Scenes/`) into your main scene.
6. Run your game – the weather will automatically start changing.

> **Note:** This plugin is written entirely in GDScript, so the standard version of Godot is all you need.

##  Quick Start <OPTIONAL>

1. Add your player node to the scene. The rain and snow systems will automatically find it if the node is named `Player` (any casing).
2. Add a `DirectionalLight3D` node for the sun – the cloud shaders will find it automatically.
3. (Optional) Add a `WorldEnvironment` node if you don’t already have one – the fog and cloud dimming will use it.
4. Press play and watch the weather evolve! You can tweak cloud types, rain amount, snow coverage, thunder frequency, and more in the Inspector.

##  Cloud Types

| Cloud | Description |
|-------|-------------|
| **Nimbostratus** | Thick, dark storm clouds that dim the environment and bring heavy rain. |
| **Cumulonimbus** | A 10 km tall storm cloud that rolls in over the horizon (see Storm clouds). |
| **Stratocumulus** | A low blanket of lumpy grey rolls with bright gaps. Most common in autumn and winter: `Stratocumulus Chance`. |
| **Stratus** | Flat, grey overcast sheets with soft edges and drifting holes. |
| **Cumulus** | Puffy, billowy clouds that float at medium altitude. |
| **Altocumulus** | Smaller, grouped popcorn‑like clouds with wind‑driven movement. |
| **Cirrus** | Wispy high‑altitude clouds (rendered in the sky shader). |

## Weather Cycle

The weather is driven by a noise‑based cloud orchestrator that smoothly transitions between:

- Clear / partly cloudy
- Light rain or drizzle
- Heavy rain / thunderstorms (with thunder & lightning)
- Snow (with accumulation on the ground via a snow accumulator)
- Mixed rain & snow (wintry mix)

Temperature decides whether it rains or snows, and it drifts slowly on its own. Set its range with `min_temperature` / `max_temperature` on the **CloudOchestrator** node, and the rain/snow switch point with `snowStartTemp` / `snowFullTemp` on the root node.

All transitions are smoothed over time, and the weather never repeats – the noise seed ensures endless variation.

## Customization

Every cloud type has its own Inspector section with parameters like:

- Coverage speed, precipitation darkening, edge softness
- Wind speed & direction
- Puff scale, contrast, warp strength
- … and many more – all documented with tooltips.

You can create your own weather states by editing the `WeatherState` resource.

## License

This project is licensed under the MIT License – see the [LICENSE](LICENSE) file for details.

## Seasons

Seasons are off by default. Turn on `Enabled` on the **SeasonManager** node to use them.

- Each season has its own temperature, share of clear skies, heaviest weather and speed of change. Edit them in `Dynamic Weather/Seasons`, or make your own `WeatherSeason` resource and add it to the list.
- The temperature follows the season, the time of day and the clouds. Without seasons it drifts by itself, as set on **CloudOrchestrator**.
- `Days Per Season` is 7 by default. The Sun node's `Day Length` sets how long a day is.
- The sun is high and up for long in summer, low and short in winter. `Latitude` sets how strong this is. The full moon does the opposite.
- From code: `set_season_by_name("Winter")`, `set_time_of_day(0.5)`, and the signals `SeasonChanged(season, season_name)` and `DayPassed(day)`.

**Testing:** press **F1** while the game runs to pick a season, day, time, weather, cloud types and cloud quality. The panel is not included in release exports. Delete the **SeasonTestPanel** node if you don't need it.

## Storm clouds

Some storms come with a cumulonimbus, a cloud 10 km tall. You see it on the horizon first, with lightning inside, then it rolls in, brings the storm and drifts away. Needs the volumetric clouds (Forward+).

- On **CloudOrchestrator**: `Storm Clouds` turns them on or off, `Storm Cloud Chance` sets how many storms have one, and `Storm Warning` how early you see it.
- From code: `approach_storm(25.0)` lets a storm roll in and break loose after 25 seconds. `hold_weather(-1.0)` gives the weather back.

## Lightning

Storms strike with random, branching bolts, set on the **ThunderController** node. Every flash is followed by its own thunder: a crack when it is close, a rumble when it is far. `Thunder Delay` sets how long it takes to arrive.

- From code: `strike()` or `strike(position)`, and the signal `LightningStruck(where, distance)`.
- **Flashing lights:** turn off `Flicker` for one soft flash per strike, and lower `Flash Energy`. Consider offering this in your game's settings.

## Sound

Rain and thunder are separate: rain on **RainController**, thunder on **ThunderController**. Each has its own volume and `Bus`, so you can give them their own volume settings. Use rain recordings without thunder in them. They are looped for you.

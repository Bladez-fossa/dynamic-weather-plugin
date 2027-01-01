# Dynamic Weather Plugin for Godot 4

A lightweight, precipitation‑driven dynamic weather system that adds realistic clouds,
rain, snow, thunder, lightning, and fog to your 3D Godot projects.

![A day of weather: clouds, sunset, a moon halo, a red dawn and a storm](screenshots/weather.gif)

| | |
|---|---|
| ![Sunset](screenshots/sunset.jpg) | ![A storm cloud on the horizon](screenshots/storm_cloud.jpg) |
| ![Lightning](screenshots/lightning.jpg) | ![The moon with a halo](screenshots/night.jpg) |
| ![Snow that stays outside](screenshots/snow.jpg) | ![A red dawn in the rain](screenshots/dawn.jpg) |

## Features

- **8 procedurally generated cloud types** – cumulonimbus, nimbostratus, stratus, stratocumulus, cumulus, altocumulus, cirrostratus and cirrus
- **Rain & snow particle systems** – fully automatic, follow the player, intensity blends smoothly
- **Thunder & lightning** – audio and visual flashes triggered during heavy storms
- **Dynamic fog overlay** – reduces visibility during heavy precipitation
- **Day/night cycle** – sunrises and sunsets in changing colours, a moon with real phases and the real stars
- **Automatic setup** – all nodes find their dependencies without manual wiring
- **One line to control it** – `set_weather("storm")`
- **Save and load** – the same weather, date and snow after loading a game
- **Muffled indoors** – rain and thunder sound softer and duller under a roof
- **Customisable** – about 190 settings, all [explained below](#all-settings) and in the Inspector

## Installation

1. Download or clone this repository.
2. Copy the `addons/Dynamic Weather` folder into your Godot project’s `addons/` directory.
3. Open your project in Godot 4.6 (or later).
4. Go to **Project → Project Settings → Plugins** and enable **Dynamic Weather Plugin**.
5. Drag the `weather_system.tscn` scene (inside `addons/Dynamic Weather/Scenes/`) into your main scene, or use **Project → Tools → Add Weather System**.
6. Run your game – the weather will automatically start changing.

> **Note:** This plugin is written entirely in GDScript, so the standard version of Godot is all you need.

**Want to look around first?** Open `Demo/weather_demo.tscn` and press **F6**. It has a floor, a hut and a player to walk around with. Press **F1** there to try every kind of weather. The same menu sets your walking speed.

![The weather menu](screenshots/weather_menu.jpg)

## Working with your own scene

- **Player:** nothing to set up. Rain and snow follow the active camera.
- **Sun:** the weather brings its own sun and moon, so you don't need a light. Any other `DirectionalLight3D` is turned off while you play. Add it to the group `keep_light` to keep it on, or turn off `Turn Off Other Suns` on the **Sun** node.
- **WorldEnvironment:** you don't need one. If your scene or camera has one, it shows the weather sky while you play and keeps its other settings, such as glow. Turn off `Use Scene Environment` on the weather's **WorldEnvironment** if you don't want that.
- **Roofs:** rain and snow stay outside, as long as the roof has a collider. `Roof Mask` on the **SnowAccumulator** sets which layers count. `Stop At Roofs` on **Rain** and **Snow** turns it off.

## Q&A

**I only want day and night, without the weather. How?**

Keep the whole weather system and tell it to stay clear. Put this in a script on the parent of **WeatherSystem**:

```gdscript
func _ready() -> void:
	$WeatherSystem.set_weather("clear", true)
```

Without code: turn on **Editable Children** (right-click **WeatherSystem**), turn `enabled` off on the **SeasonManager**, and set `max_precipitation` on the **CloudOrchestrator** to 0. Both ways leave a few thin streaks high up, but there is no rain or snow.

Set the clock on the **Sun**: `time_of_day` is when the game starts (0.25 is sunrise, 0.5 is noon) and `day_length` is how many seconds a whole day and night take. Don't delete the **CloudOrchestrator** for this. It is the part that keeps the sky clear: without it, the weather turns into a storm and stays that way.

**My clouds look simpler than in the pictures. Why?**

The big, soft clouds need the **Forward+** renderer. You can see and change the renderer at the top right of the editor. Mobile and Compatibility get simpler clouds.

**It rains inside my house. What's wrong?**

The roof probably has no collider, so the weather can't see it. Give it a `StaticBody3D` with a `CollisionShape3D`, or turn on `Use Collision` if it is a CSG shape. Its collision layer must be in `roof_mask` on the **SnowAccumulator**, which is layer 1 unless you change it. The muffled sound indoors needs colliders too, also on the walls.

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
| **Cirrostratus** | A thin white veil that spreads before rain or snow, with a halo around the sun and moon: `Rain Warning`. |

## Weather Cycle

The weather is driven by a noise‑based cloud orchestrator that smoothly transitions between:

- Clear / partly cloudy
- Light rain or drizzle
- Heavy rain / thunderstorms (with thunder & lightning)
- Snow (with accumulation on the ground via a snow accumulator)
- Mixed rain & snow (wintry mix)

Temperature decides whether it rains or snows, and it drifts slowly on its own. Set its range with `min_temperature` / `max_temperature` on the **CloudOrchestrator** node, and the rain/snow switch point with `snowStartTemp` / `snowFullTemp` on the root node.

All transitions are smoothed over time, and every game gets different weather. For the same weather each time, for example in multiplayer, set `Noise Seed` on **CloudOrchestrator** to any number other than 0. `current_seed` tells you which one is in use.

## Customization

Almost everything can be changed. The settings are on the nodes inside **WeatherSystem**:

1. Right-click **WeatherSystem** in the Scene dock and turn on **Editable Children**.
2. Click a node, such as **Sun** or **CloudOrchestrator**, and change it in the Inspector.

Your changes are saved in your own scene, so the plugin stays as it is. Good ones to start with:

| I want… | Node | Setting |
|---|---|---|
| longer days | Sun | `day_length` |
| more sunshine | CloudOrchestrator | `clear_sky_chance` |
| slower weather | CloudOrchestrator | `noise_speed` |
| a world without snow | CloudOrchestrator | `min_temperature` above 2 |
| seasons | SeasonManager | `enabled` |
| more colourful sunsets | WorldEnvironment | `dusk_vividness` |
| better or faster clouds | WorldEnvironment | `cloud_quality` |
| brighter nights | Moon, WorldEnvironment | `moonlight_energy`, `night_darkness` |
| faster snow cover | SnowAccumulator | `seconds_to_cover` |
| less thunder | ThunderController | `min_delay`, `max_delay` |

Every setting there is, with its default, is listed under [All settings](#all-settings).

## Choosing the weather yourself

```gdscript
$WeatherSystem.set_weather("storm")
$WeatherSystem.set_weather("auto")          # let it change by itself again
$WeatherSystem.set_weather("snow", true)    # there at once, without fading
```

The names are `clear`, `fair`, `cloudy`, `drizzle`, `rain`, `storm` and `snow`. It fades over and stays until you choose something else. If it is too warm for snow or too cold for rain, the temperature changes along. `get_weather()` tells you what it is like now, in the same words, so people can run for shelter when it is `"rain"`.

**Your own weather:** `set_weather()` also takes a `DynamicWeatherState` resource, one of yours or an included one such as `StormWeather.tres`. `NimboWeight` brings the rain or snow, `Temperature` decides which. For anything in between there is `hold_weather()` on **CloudOrchestrator**: 0 is clear, 0.5 is grey and 1 is a storm.

## Saving and loading

Your game saves its own files. The weather only gives you a small Dictionary to put in them:

```gdscript
save_data["weather"] = $WeatherSystem.get_save_data()

$WeatherSystem.load_save_data(save_data.get("weather", {}))
```

It holds the time and date, the weather now and still to come, storm clouds on their way, snow on the ground, the moon and the place of the clouds. Everything in it is plain numbers and text, so it works in JSON as well. Your settings from the Inspector are not saved. If your game changes those while playing, save them yourself.

In multiplayer, send the same Dictionary to a player who joins, and they start with the same sky.

## Seasons

Seasons are off by default. Turn on `Enabled` on the **SeasonManager** node to use them.

- Each season has its own temperature, share of clear skies, heaviest weather and speed of change. Edit them in `Dynamic Weather/Seasons`, or make your own `DynamicWeatherSeason` resource and add it to the list.
- The temperature follows the season, the time of day and the clouds. Without seasons it drifts by itself, as set on **CloudOrchestrator**.
- `Days Per Season` is 7 by default. The Sun node's `Day Length` sets how long a day is.
- The sun is high and up for long in summer, low and short in winter. `Latitude` sets how strong this is. The full moon does the opposite.
- From code: `set_season_by_name("Winter")`, `set_time_of_day(0.5)`, and the signals `SeasonChanged(season, season_name)` and `DayPassed(day)`.

**Testing:** press **F1** while the game runs to pick a season, day, time, weather, cloud types and cloud quality, and to adjust the sun. It also shows the line of code for whatever you click, ready to copy. The panel is not included in release exports. Delete the **SeasonTestPanel** node if you don't need it.

## Sun

On the **Sun** node: `Sun Color`, `Sun Brightness` (how bright it looks in the sky) and `Sunlight Energy` (how strongly it lights the ground). `Round Sun And Moon` on **WorldEnvironment** keeps both round at the edge of the screen. Turn it off for split screen.

## Wind

The wind picks up in bad weather, and some days are windier than others. It moves the clouds, slants the rain and drives the snow. `Cloud Wind Speed` and `Cloud Wind Angle` on **WorldEnvironment** set how fast and which way. In your own `DynamicWeatherState` it is `WindSpeed`, from 0 (still) to 1 (storm).

## Low clouds take turns

Cumulus, stratus, stratocumulus and nimbostratus live at the same height, so only the strongest one is shown at a time. The others fade out first. High clouds (cirrus, cirrostratus, altocumulus) and the storm cloud mix with all of them.

## Sunrise and sunset

Every sunrise and sunset gets its own colours: golden, orange, red or pink. On **WorldEnvironment**, `Dusk Vividness` sets how strong they are and `Dusk Variation` how much they differ. `Sunrise Boost` gives mornings extra colour. From code, `new_dusk_colors()` picks new ones right away.

## Moon and stars

The moon goes through its phases (`Lunar Cycle Days` on the **Moon** node) and lights the ground at night. The stars turn slowly behind it: `Star Speed` on **WorldEnvironment**, where 0 keeps them still. `Moon Radius`, `Moon Light` and `Star Brightness` are in the sky material on the same node.

## Always day or always night

Set `Day Night` on the **Sun** node to `Always Day` or `Always Night`. Time and the calendar go on, but the sun circles around the sky without setting, or without rising, as it does near the poles. It can be changed while playing.

## Cloud changes

Clouds form and dissolve slowly, over about 15 seconds: `Cloud Change Time` on **WorldEnvironment**. After a cut or a time skip, call `hurry_clouds()` on it to let them catch up at once.

## Speed

Clouds are the most expensive part. `Cloud Quality` on **WorldEnvironment** has Low, Medium and High. If the graphics chip can't reach `Keep Fps` (40 by default), the clouds are drawn at a lower resolution until it can again. Set it to 0 to always keep the chosen quality.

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

Indoors both sound softer and duller. The weather looks around the camera for walls and roofs, so an open door or a porch lets more through than a closed room. They need colliders. `Indoor Muffle` on both nodes sets how strong it is, and 0 turns it off.

## All settings

Click a node to unfold its settings. In the Inspector the names have spaces and capitals: `day_length` is **Day Length**. Hover over one there to read the same explanation.

⏱ = only read when the game starts. Everything else can also be changed while playing.

### The weather

<details>
<summary><b>WeatherSystem</b>: fading, rain or snow, and when it storms</summary>

| Setting | Default | Range | What it does |
|---|---|---|---|
| `CurrentState` | ClearWeather.tres |  | The weather the game starts with. |
| `TargetState` | StormWeather.tres |  | The first weather it changes to. After that the CloudOrchestrator takes over. |
| `TransitionDuration` | 3 |  | How long one weather takes to fade into the next, in seconds. |
| `snowStartTemp` | 2 |  | At or above this temperature (°C) everything falls as rain. |
| `snowFullTemp` | -1 |  | At or below this temperature (°C) everything falls as snow. In between you get a mix of rain and snow. |
| `stormPrecipWeight` | 0.6 |  | How heavy the weather has to be before it counts as a storm, from 0 to 1. Lower = thunder in lighter rain. |
| `stormNimboWeight` | 0.7 |  | How thick the rain clouds have to be before it counts as a storm, from 0 to 1. A storm needs both. |

</details>

<details>
<summary><b>CloudOrchestrator</b>: how the weather changes by itself</summary>

With seasons on, the season decides the temperature, `clear_sky_chance`, `stratocumulus_chance` and the heaviest weather.

| Setting | Default | Range | What it does |
|---|---|---|---|
| `noise_speed` | 0.015 |  | How fast the weather changes. Lower = slower and calmer. |
| `noise_seed` | 0 |  | 0 = different weather in every game. Any other number gives the same weather each time, for example so that all players in a multiplayer game see the same. ⏱ |
| `min_precipitation` | 0 |  | The best weather that can happen: 0 = a clear sky, 0.5 = always at least grey. |
| `clear_sky_chance` | 0.25 | 0 to 0.8 | Share of the time with a sunny, almost cloudless sky: 0.25 = about a quarter. Only works fully when Min Precipitation is 0. Storms stay as common as before. |
| `stratocumulus_chance` | 0.35 | 0 to 1 | How often grey days have stratocumulus: lumpy rolls with gaps between them, instead of a flat grey sky. Needs the volumetric clouds. Seasons have their own value. |
| `max_precipitation` | 1 |  | The worst weather that can happen: 0.45 = clouds only, 0.6 = steady rain, 1 = storms. |
| `min_temperature` | -12 |  | Coldest possible temperature in °C. Raise it above 2 for a world without snow. |
| `max_temperature` | 24 |  | Warmest possible temperature in °C. Lower it below -1 for a world with only snow. |
| `temperature_speed` | 0.006 |  | How fast temperature drifts. Slower than the clouds, so cold spells last. |
| `rain_warning` | 40 | 0 to 300 | Before rain or snow a thin white veil (cirrostratus) slowly covers the sky, with a halo around the sun. This is how many seconds before. 0 = never. |
| `storm_clouds` | on |  | Show a cumulonimbus: a huge cloud that comes over the horizon before a storm, brings it, and moves away afterwards. Needs the volumetric clouds. |
| `storm_warning` | 35 | 5 to 300 | How long before a storm you can see it coming, in seconds. |
| `storm_cloud_chance` | 0.4 | 0 to 1 | Share of the storms that come with this cloud. The others grow out of the rain. |
| `update_threshold` | 0.05 |  | The weather only changes when it would be at least this different, from 0 to 1. Lower = more small changes. |
| `min_push_interval` | 6 |  | Shortest time between two changes, in seconds. |

</details>

<details>
<summary><b>SeasonManager</b>: the calendar</summary>

| Setting | Default | Range | What it does |
|---|---|---|---|
| `enabled` | off |  | Turn seasons on or off, in the Inspector or while playing. |
| `seasons` | spring, summer, autumn, winter |  | The seasons of a year, in order. Click one to change its weather. Left empty, it uses the four from the "Seasons" folder. |
| `days_per_season` | 7 | 1 to 365 | Length of one season, in in-game days. The Sun node sets how long a day is. |
| `transition_days` | 2 | 0 to 60 | The last days of a season slowly turn into the next one. |
| `start_season` | 0 |  | The season the game starts in: 0 is the first one in the list. |
| `latitude` | 40 | -66 to 66 | How far the world is from the equator, in degrees. It decides how high the sun climbs: 10 = tropical, high all year, 40 = mild, 60 = far north, always low. Close to the equator the days stay about 12 hours long, as they do on Earth. Below 0 is the southern half, where the sun crosses the other side of the sky. |

</details>

<details>
<summary><b>DynamicWeatherSeason</b>: one season, a resource</summary>

The four in the `Seasons` folder are ready to use. Make your own with **New Resource → DynamicWeatherSeason** and add it to `seasons` on **SeasonManager**. Defaults here are those of a new, empty season.

| Setting | Default | Range | What it does |
|---|---|---|---|
| `season_name` | Season |  | The name you use in set_season_by_name(). |
| `daylight_hours` | 12 | 7 to 17 | How long the sun is up, in hours. Longer days also bring a higher sun. See Latitude on the SeasonManager node. |
| `night_temperature` | 5 |  | Coldest moment of a normal night, in °C. |
| `day_temperature` | 15 |  | Warmest moment of a normal sunny day, in °C. |
| `temperature_variation` | 3 | 0 to 15 | How much warmer or colder some days are than normal, in °C. |
| `clear_sky_chance` | 0.25 | 0 to 0.8 | Share of the time with a sunny, almost cloudless sky. |
| `stratocumulus_chance` | 0.35 | 0 to 1 | How often grey days have stratocumulus, lumpy rolls with gaps between them, instead of a flat grey sky. |
| `max_precipitation` | 1 | 0 to 1 | Heaviest weather that can happen: about 0.45 = clouds only, 0.6 = steady rain, 1 = storms. |
| `weather_speed` | 1 | 0.1 to 5 | How quickly the weather changes: 2 = twice as fast as normal. |

</details>

<details>
<summary><b>DynamicWeatherState</b>: your own weather, a resource</summary>

Make one with **New Resource → DynamicWeatherState** and give it to `set_weather()`.

| Setting | Default | Range | What it does |
|---|---|---|---|
| `Humidity` | 0 |  | Not used by the weather itself. Free for your own game. |
| `CloudCoverage` | 0 |  | How much of the sky is covered, from 0 to 1. For your own game to read: the clouds follow the weights below. |
| `Precipitation` | 0 |  | How bad the weather is: 0 = calm, 1 = storm. Darkens the clouds, and decides together with NimboWeight whether there is thunder. |
| `WindSpeed` | 0 | 0 to 1 | How hard the wind blows: 0 = still, 1 = storm. Moves the clouds, rain and snow. |
| `Temperature` | 15 |  | Air temperature in °C. Decides whether precipitation falls as rain or snow. |
| `FogDensity` | 0 |  | Haze in the sky, from 0 to 1. |
| `LightMultiplier` | 1 |  | Brightness of the sky and the light: 1 = normal, 0.3 = a dark storm. |
| `CirrusWeight` | 0 |  | Thin streaks high up, from 0 to 1. |
| `CirrostratusWeight` | 0 |  | A thin white veil with a halo around the sun, from 0 to 1. |
| `AltocumulusWeight` | 0 |  | Rows of small puffs, from 0 to 1. |
| `CumulusWeight` | 0 |  | Puffy heaps, from 0 to 1. |
| `StratusWeight` | 0 |  | A flat grey sheet, from 0 to 1. Without nimbostratus it brings drizzle. |
| `StratocumulusWeight` | 0 |  | Lumpy grey rolls with gaps, from 0 to 1. |
| `NimboWeight` | 0 |  | Thick rain clouds, from 0 to 1. They bring the rain or snow. |
| `RainIntensity` | 0 |  | Worked out from NimboWeight and Temperature. Read it, setting it does nothing. |
| `DrizzleBlend` | 0 |  | Worked out from StratusWeight and NimboWeight. Read it, setting it does nothing. |
| `SnowIntensity` | 0 |  | Worked out from NimboWeight and Temperature. Read it, setting it does nothing. |

</details>

### Sun, moon and sky

<details>
<summary><b>Sun</b>: time of day and sunlight</summary>

| Setting | Default | Range | What it does |
|---|---|---|---|
| `time_of_day` | 0.5 | 0 to 1 | The time when the game starts: 0 = midnight, 0.25 = sunrise, 0.5 = noon, 0.75 = sunset. Read or change it while playing. |
| `day_length` | 120 |  | Length of a whole day and night, in seconds. |
| `day_night` | Cycle | 0 = Cycle, 1 = Always Day, 2 = Always Night | Cycle: day and night follow each other. Always Day and Always Night: time goes on, but the sun circles around the sky without setting, or without rising, as it does near the poles. |
| `sun_color` | `#fff5db` |  | Colour of the sun in the sky, of its light on the ground and on the clouds. |
| `sun_brightness` | 3 | 0 to 10 | How bright the sun and the glow around it look in the sky. This doesn't light the ground. |
| `sunlight_energy` | 1.3 | 0 to 5 | How strongly the sun lights the ground and everything on it. |
| `turn_off_other_suns` | on |  | Turn off other DirectionalLights in your scene, or there would be two suns and light all night. Lights in the group "keep_light" stay on. ⏱ |

</details>

<details>
<summary><b>Moon</b>: phases and moonlight</summary>

| Setting | Default | Range | What it does |
|---|---|---|---|
| `lunar_cycle_days` | 29.5 | 1 to 60 | Days from one full moon to the next. The real moon takes 29.5. |
| `start_phase` | 0.5 | 0 to 1 | Where in the cycle the moon starts: 0 = new moon, 0.5 = full moon. ⏱ |
| `orbit_tilt` | 5 | 0 to 30 | How far the moon's path is tilted away from the sun's, in degrees. The real tilt is about 5. |
| `orbit_speed` | 0.05 |  | Orbit speed in radians per second, only used if there is no sun to follow. |
| `moonlight_enabled` | on |  | Let the moon light up the ground at night. |
| `moonlight_energy` | 0.17 | 0 to 1 | Brightness under a full moon, high in a clear sky. |
| `moonlight_color` | `#bdd1ff` |  | Colour of the moonlight on the ground. |
| `moonlight_shadows` | off |  | Shadows look great but cost performance. |

</details>

<details>
<summary><b>WorldEnvironment</b>: the clouds, their quality, sunsets and the night</summary>

| Setting | Default | Range | What it does |
|---|---|---|---|
| `use_scene_environment` | on |  | If your scene or camera has an environment of its own, put the weather sky in it while the game runs. Its other settings, such as glow and tonemapping, stay as they are. ⏱ |
| `volumetric_clouds` | on |  | 3D clouds in the sky. Turn off for the simple clouds, which are faster. Needs Forward+: the Mobile and Compatibility renderers always use the simple ones. |
| `cloud_quality` | Medium | 0 = Low, 1 = Medium, 2 = High | Medium and High draw the clouds at half the screen resolution, Low at a quarter. High adds small lumps, wisps and finer shadows, and shows the clouds in reflections. Low is blocky, but useful for integrated graphics on big screens. |
| `keep_fps` | 40 | 0 to 120 | If the graphics chip can't reach this many frames per second, the clouds are drawn at a lower resolution until it can again. 0 = always keep the chosen quality. |
| `cloud_wind_speed` | 15 |  | How fast the wind carries the volumetric clouds, in metres per second. |
| `cloud_wind_angle` | 45 | 0 to 360 | Direction the wind blows towards, in degrees. |
| `storm_cloud_boil` | 45 | 0 to 200 | How fast the big storm cloud boils upwards, in metres per second. 0 = frozen. |
| `round_sun_and_moon` | on |  | Cameras stretch the sun and moon into eggs near the edge of the screen. This keeps them round. Turn it off for split screen, where every view would need its own correction. |
| `dusk_vividness` | 1.15 | 0 to 2 | How strong the colours are: 0 = grey, 1 = natural, 2 = like a postcard. |
| `dusk_variation` | 0.7 | 0 to 1 | How much every sunrise and sunset differs from the last: golden, orange, red or pink. |
| `sunrise_boost` | 0.5 | 0 to 1 | Extra colour in the morning. 0 = the same strength as the evening. |
| `cloud_change_time` | 15 | 1 to 120 | How long clouds take to form or dissolve, in seconds. Too fast looks unnatural. |
| `star_speed` | 0.36 | 0 to 5 | How fast the stars turn, in degrees per second. 0 = they stand still. |
| `night_darkness` | 0.65 | 0 to 1 | How much darker the sky gets at night: 0 = brightest, 1 = black. For moonlight on the ground, see the moon node. |

**Deeper: the sky material.** These have no slider on the node, because most games never need them. Set them from code:

```gdscript
var sky = $WeatherSystem/WorldEnvironment.environment.sky.sky_material
sky.set_shader_parameter("star_brightness", 2.0)
```

| Parameter | Default | What it does |
|---|---|---|
| `sun_radius` | 0.021 | Half the width of the sun in the sky, in radians. |
| `moon_radius` | 0.05 | Half the width of the moon in the sky, in radians. |
| `moon_light` | 0.5 | How bright the lit side of the moon looks. |
| `star_brightness` | 1 | How bright the stars are. |
| `cloud_base_height` | 900 | Height of the lowest cloud bases, in metres. |
| `cloud_thickness` | 1900 | Height from the lowest bases to the tallest possible tops, in metres. |
| `cloud_density` | 0.03 | How solid the clouds look. Higher = thicker, harder edges. |
| `cloud_coverage_size` | 14000 | Size of the cloud heaps, in metres. Bigger number = bigger clouds, further apart. |
| `cloud_shape_size` | 2400 | Size of the billows on each cloud, in metres. |
| `cloud_detail_strength` | 0.45 | How much the small wisps eat into the edges. |
| `cloud_max_distance` | 28000 | Clouds fade into the sky at this distance, in metres. |
| `cloud_sun_brightness` | 1.1 | Brightness of sunlight on the clouds. |
| `cloud_sky_brightness` | 1 | Brightness of the soft light coming from the rest of the sky. |
| `cloud_moon_brightness` | 0.03 | Brightness of moonlight on the clouds. |
| `cloud_shadow_strength` | 0.8 | How dark the shaded parts get. Higher = stormier. |
| `storm_cloud_height` | 9500 | Height of the big storm cloud from base to top, in metres. |
| `storm_cloud_radius` | 3800 | Half the width of the big storm cloud, in metres. The top spreads to more than twice this. |

</details>

### Rain, snow and storms

<details>
<summary><b>Rain</b>: the falling rain</summary>

| Setting | Default | Range | What it does |
|---|---|---|---|
| `rain_color_heavy` | `#b8d1f2` |  | Colour of heavy rain. |
| `rain_color_light` | `#e0ebfa` |  | Colour of light rain. |
| `opacity_heavy` | 0.6 | 0 to 1 | How visible heavy rain is. |
| `opacity_light` | 0.55 | 0 to 1 | How visible light rain is. |
| `max_amount` | 9000 | 100 to 10000 | Drops in the air in the heaviest rain. ⏱ |
| `light_rain_amount` | 6000 | 100 to 10000 | Drops in the air in the thickest drizzle. ⏱ |
| `storm_slant` | 16 | 0 to 60 | How far storm wind pushes the rain over, in degrees. Gusts vary around this. |
| `stop_at_roofs` | on |  | Keep the rain out from under roofs, bridges and trees. Needs colliders on them. What counts as a roof is set on the SnowAccumulator node: Roof Mask. |
| `splash_rate` | 600 | 0 to 1000 | Splashes per second in the heaviest rain. 0 turns them off. |
| `splash_mask` | 1 |  | What rain can land on. |

</details>

<details>
<summary><b>Snow</b>: the falling snow</summary>

| Setting | Default | Range | What it does |
|---|---|---|---|
| `snow_base_color` | `#ebf5ff` |  | Colour of the flakes. |
| `flake_softness` | 0.45 | 0 to 1 | 0 = crisp flakes, 1 = soft blobs. ⏱ |
| `flake_arm_blend` | 0.5 | 0 to 1 | How much of the six-armed star shape shows on flakes close to the camera. ⏱ |
| `flake_size` | (0.02, 0.055) |  | Size of the smallest and largest flakes, in metres. ⏱ |
| `max_amount` | 7000 | 100 to 20000 | Flakes in the air in the heaviest snow. ⏱ |
| `blizzard_wind` | 5 | 0 to 20 | Sideways speed of the flakes in the heaviest snow, in metres per second. |
| `stop_at_roofs` | on |  | Keep the flakes out from under roofs, bridges and trees. Needs colliders on them. What counts as a roof is set on the SnowAccumulator node: Roof Mask. |

</details>

<details>
<summary><b>SnowAccumulator</b>: snow on the ground, and what counts as a roof</summary>

A new colour, slope, patch size or sparkle shows the next time snow starts to settle.

| Setting | Default | Range | What it does |
|---|---|---|---|
| `enabled` | on |  | Turn snow on the ground on or off. |
| `cover_everything` | on |  | Cover every mesh in the scene, or only the ones in the group "snow_ground". |
| `seconds_to_cover` | 60 | 1 to 1800 | Seconds of heavy snow until the ground is completely white. |
| `seconds_to_melt` | 90 | 1 to 1800 | Seconds until a full cover has melted at 5 °C. Warmer air and rain melt it faster. |
| `sun_warmth` | 5 | 0 to 20 | How many degrees warmer than the air the snow gets in full sunshine, so it can melt on a sunny day just below freezing. Clouds and night take it away. 0 = off. |
| `start_amount` | 0 | 0 to 1 | Snow already on the ground when the game starts. |
| `snow_color` | `#e6edfa` |  | Colour of the snow on the ground. |
| `slope_limit` | 0.55 | 0 to 1 | Steepest surface snow stays on: 0 = even walls, 1 = only flat ground. |
| `patch_size` | 14 |  | Size of the patches while the ground is half covered, in metres. |
| `sparkle` | 0.35 | 0 to 1 | How much the snow glitters in the sun. 0 = not. |
| `respect_roofs` | on |  | Keep the ground dry under roofs, bridges and trees. Needs colliders on them. |
| `roof_mask` | 1 |  | What counts as a roof, for the ground and for falling rain and snow. ⏱ |

</details>

<details>
<summary><b>ThunderController</b>: lightning and thunder</summary>

| Setting | Default | Range | What it does |
|---|---|---|---|
| `thunder_sounds` | 3 sounds |  | Every flash plays one of these: rumbles, for lightning far away. |
| `close_thunder_sounds` | 3 sounds |  | Sharp cracks, for lightning closer than Close Distance. Left empty, the ones above are used. |
| `close_distance` | 1300 |  | Lightning closer than this uses the close sounds, in metres. |
| `bus` | Master |  | The audio bus to play on, for example one with its own volume setting in your game. |
| `indoor_muffle` | 1 | 0 to 1 | How much softer and duller it sounds indoors: 0 = no difference. Walls and roofs need colliders. Which layers count is set on the SnowAccumulator node: Roof Mask. |
| `min_delay` | 5 |  | Shortest time between two flashes in a storm, in seconds. |
| `max_delay` | 20 |  | Longest time between two flashes in a storm, in seconds. |
| `volume_min_db` | -5 |  | Loudness of the quietest thunder, in decibels. |
| `volume_max_db` | 0 |  | Loudness of the loudest thunder, in decibels. |
| `pitch_min` | 0.9 |  | Lowest pitch. Every clap differs a little, so the same sound does not get boring. |
| `pitch_max` | 1.1 |  | Highest pitch. |
| `flash_energy` | 16 |  | How bright a close strike lights up the ground. |
| `bolt_chance` | 0.8 | 0 to 1 | Share of the flashes with a visible bolt. The rest stay hidden in the clouds. |
| `flicker` | on |  | Flicker like real lightning. Turn off for one soft flash, for players who are sensitive to flashing light. |
| `min_distance` | 600 |  | The closest lightning strikes, in metres. |
| `max_distance` | 2800 |  | The furthest lightning strikes, in metres. |
| `in_view_chance` | 0.7 | 0 to 1 | Chance that it strikes somewhere in front of the camera, so players get to see it. |
| `cloud_height` | 1050 |  | Height of the storm clouds the bolt comes out of, in metres. |
| `thunder_delay` | 1 | 0 to 3 | How long the thunder takes to arrive, in seconds for every kilometre. Real sound takes 3. Less makes it easier to hear which flash it belongs to. 0 = at once. |

</details>

<details>
<summary><b>RainController</b>: the sound of rain</summary>

| Setting | Default | Range | What it does |
|---|---|---|---|
| `light_rain_sound` | rain_light_loop.ogg |  | The sound of drizzle and light rain. ⏱ |
| `heavy_rain_sound` | rain_heavy_loop.ogg |  | The sound of heavy rain. ⏱ |
| `crossfade_speed` | 3 |  | How fast one fades into the other. Higher = faster. |
| `volume_db` | 0 | -40 to 12 | Overall loudness of the rain. |
| `indoor_muffle` | 1 | 0 to 1 | How much softer and duller it sounds indoors: 0 = no difference. Walls and roofs need colliders. Which layers count is set on the SnowAccumulator node: Roof Mask. |
| `bus` | Master |  | The audio bus to play on, for example one with its own volume setting in your game. |

</details>

<details>
<summary><b>StormFog</b>: the mist in heavy rain and snow</summary>

| Setting | Default | Range | What it does |
|---|---|---|---|
| `day_fog_color` | `#b4bdd7` |  | Colour of the mist in rain and snow by day. |
| `night_fog_color` | `#08090e` |  | The same at night. |

</details>

### Simple clouds

These four are only used when there are no volumetric clouds: in the Mobile and Compatibility renderers, or with `volumetric_clouds` off. In Forward+ they change nothing, except the light settings on **NimboStratusSystem**, which always count: `light_speed`, `ambient_base_energy`, `ambient_dim_min` and `coverage_dim_threshold`.

<details>
<summary><b>NimboStratusSystem</b>: rain clouds, and how dark a storm gets</summary>

| Setting | Default | Range | What it does |
|---|---|---|---|
| `coverage_speed` | 1.4 |  | How fast these clouds appear and disappear. Higher = faster. |
| `precip_speed` | 0.015 |  | How fast they darken when the weather gets worse. Higher = faster. |
| `light_speed` | 0.08 |  | How fast the light in the scene follows the weather. Higher = faster. |
| `ambient_base_energy` | 0.1 |  | Soft light from all around under an open sky. |
| `ambient_dim_min` | 0.3 |  | Soft light from all around under thick clouds, before Light Multiplier takes some away. |
| `coverage_dim_threshold` | 0.3 |  | How much rain cloud it takes before the sunlight on the ground starts to fade, from 0 to 1. |
| `storm_darkness` | 0.65 |  | How dark the clouds get in bad weather. Higher = darker. |
| `bottom_erosion` | 0.22 |  | How ragged the underside is. Higher = more ragged. |
| `edge_softness` | 0.3 |  | How soft the edges are. Higher = softer. |
| `coverage_fade_range` | 0.65 |  | How gradually they fill the sky. Higher = more gradual. |
| `light_brightness` | 0.1 |  | Brightness of the sunlight on them. |

</details>

<details>
<summary><b>StratusSystem</b>: flat grey sheets</summary>

| Setting | Default | Range | What it does |
|---|---|---|---|
| `coverage_speed` | 1.5 |  | How fast these clouds appear and disappear. Higher = faster. |
| `precip_speed` | 2 |  | How fast they darken when the weather gets worse. Higher = faster. |
| `coverage_fade_range` | 0.7 |  | How gradually they fill the sky. Higher = more gradual. |
| `edge_softness` | 0.2 |  | How soft the edges are. Higher = softer. |
| `storm_darkness` | 0.75 |  | How dark they get in bad weather. Higher = darker. |
| `light_brightness` | 0.1 |  | Brightness of the sunlight on them. |
| `bottom_erosion` | 0.15 |  | How ragged the underside is. Higher = more ragged. |

</details>

<details>
<summary><b>CumulusSystem</b>: puffy heaps</summary>

| Setting | Default | Range | What it does |
|---|---|---|---|
| `cloud_count` | 20 |  | How many clouds there are. ⏱ |
| `spawn_radius` | 800 |  | How far around the camera they float, in metres. ⏱ |
| `cloud_height` | 400 |  | Height of the clouds, in metres. ⏱ |
| `height_variance` | 40 |  | How much higher or lower some of them are, in metres. ⏱ |
| `min_scale` | 80 |  | Size of the smallest cloud, in metres. ⏱ |
| `max_scale` | 200 |  | Size of the largest cloud, in metres. ⏱ |
| `coverage_speed` | 0.5 |  | How fast they appear and disappear. Higher = faster. |
| `wind_speed` | 0.15 |  | How fast the wind carries them. |
| `wind_angle_degrees` | 45 |  | Which way the wind blows, in degrees. |
| `turbulence` | 0.4 |  | How much their shape churns. |

</details>

<details>
<summary><b>AltoCumulusSystem</b>: small puffs, high up</summary>

| Setting | Default | Range | What it does |
|---|---|---|---|
| `coverage_speed` | 1.2 |  | How fast these clouds appear and disappear. Higher = faster. |
| `precip_speed` | 2 |  | How fast they darken when the weather gets worse. Higher = faster. |
| `plane_size` | 3000 |  | Width of the cloud layer around the camera, in metres. ⏱ |
| `shell_heights` | 180.0, 210.0 |  | Height of each layer, in metres. More layers look thicker and cost more. ⏱ |
| `wind_dir` | (1.0, 0.3) |  | Which way they drift, as x and z. |
| `wind_speed` | 1 | 0 to 10 | How fast they drift. |
| `min_coverage_threshold` | 0 | 0 to 1 | How many gaps there are when only a few clouds are wanted. Higher = emptier sky. |
| `max_coverage_threshold` | 0 | -0.5 to 1 | How many gaps there are when the most clouds are wanted. Lower = fuller sky. |
| `coverage_smoothness` | 0.2 | 0.05 to 0.5 | How soft the edges of the puffs are. |
| `shape_speed` | 1.847 | 0.1 to 3 | How fast the puffs change shape with the weather. |

</details>

### Testing

<details>
<summary><b>SeasonTestPanel</b>: the F1 menu</summary>

| Setting | Default | Range | What it does |
|---|---|---|---|
| `enabled` | on |  | Turn the panel off without deleting this node. |
| `toggle_key` | F1 |  | The key that opens and closes it. |
| `write_log` | off |  | Print the frame rate and the weather every 5 seconds, to find out what makes it slow. |

</details>

### From code

Everything in the tables can be read and changed from a script:

```gdscript
$WeatherSystem/Sun.day_length = 1200.0                   # a day of 20 minutes
$WeatherSystem/CloudOrchestrator.clear_sky_chance = 0.6  # sunnier
```

<details>
<summary><b>All functions</b></summary>

| Node | Function | What it does |
|---|---|---|
| WeatherSystem | `set_weather(weather, right_now = false)` | Choose the weather by name, or give it a `DynamicWeatherState`. `"auto"` lets it change by itself again. |
| WeatherSystem | `get_weather()` | The weather now, in one word. |
| WeatherSystem | `get_save_data()`, `load_save_data(data)` | For your saved games. |
| CloudOrchestrator | `hold_weather(amount, falling = "")` | Keep the weather between 0 (clear) and 1 (storm). `falling` can be `"rain"` or `"snow"`. -1 lets it change by itself again. |
| CloudOrchestrator | `hold_clouds(weights)` | Show only these clouds, for example `{"Cumulus": 0.7, "Cirrus": 0.5}`. Names: Cirrus, Cirrostratus, Altocumulus, Cumulus, Stratocumulus, Stratus, Nimbo, Cumulonimbus. `{}` goes back to normal. |
| CloudOrchestrator | `approach_storm(seconds = 25.0)` | Let a storm roll in from the horizon. |
| SeasonManager | `set_season(index)`, `set_season_by_name(name)`, `get_season_name()` | Jump to a season, or ask which one it is. |
| SeasonManager | `set_time_of_day(time)`, `get_time_of_day()` | The clock: 0 = midnight, 0.5 = noon. The date stays the same. |
| SeasonManager | `get_today()` | The weather of today as a `DynamicWeatherSeason`, including the change into the next season. |
| Sun | `get_sun_strength()` | How strongly the sun would shine without clouds: 0 = night, 1 = straight above. |
| Sun | `get_daylight_hours()` | How long the sun is up today. |
| Sun | `set_path(latitude, daylight_hours)` | Choose the sun's path yourself. With seasons on, the season does this. |
| Moon | `get_moonlight()`, `get_phase_light()` | How bright moonlight is now, and how much of the moon is lit, from 0 to 1. |
| WorldEnvironment | `hurry_clouds(seconds = 6.0)` | Let the clouds catch up quickly, for example after a cut. |
| WorldEnvironment | `new_dusk_colors()` | New colours for this sunrise or sunset. |
| WorldEnvironment | `get_storm_position()` | Where the big storm cloud stands. `Vector3.INF` if there is none. |
| WorldEnvironment | `has_volumetric_clouds()`, `is_quality_lowered()` | Whether the 3D clouds are on, and whether `keep_fps` has lowered them. |
| ThunderController | `strike(where)` | Lightning right now, in any weather. Leave `where` out for a random place. |
| Snow | `get_snowfall()` | How hard it is snowing, from 0 to 1. |
| SnowAccumulator | `set_accumulation(amount)`, `clear()` | Set or remove the snow on the ground. `accumulation` tells you how much there is. |
| SnowAccumulator | `set_intensity(amount)` | Use your own snowfall for the ground. -1 follows the weather again. |

</details>

<details>
<summary><b>All signals</b></summary>

| Node | Signal | When |
|---|---|---|
| WeatherSystem | `StormStateChanged(active)` | A storm starts or ends. |
| WeatherSystem | `WeatherTransitionStarted(target_state)` | The weather starts to change. |
| WeatherSystem | `WeatherTransitionCompleted(final_state)` | It has finished changing. |
| WeatherSystem | `WeatherUpdated(current_state)` | Ten times a second, with the weather of that moment. |
| SeasonManager | `SeasonChanged(season, season_name)` | A new season begins. |
| SeasonManager | `DayPassed(day)` | It is past midnight. |
| ThunderController | `LightningStruck(where, distance)` | Lightning strikes. |
| SnowAccumulator | `AccumulationChanged(amount)` | The snow on the ground grows or melts. |

</details>

<details>
<summary><b>All groups</b>: tell the weather how to treat your nodes</summary>

| Group | What it does |
|---|---|
| `keep_light` | This `DirectionalLight3D` stays on next to the weather's sun. |
| `no_snow` | No snow on this node and everything under it. |
| `snow_ground` | Snow on this node and everything under it, also when `cover_everything` is off. |

</details>

## Credits

- **Rain and thunder sounds:** Alex Maina (prod Pro)
- **Icon:** Rainny Pryce
- **Moon and star pictures:** NASA's Scientific Visualization Studio, from the [CGI Moon Kit](https://svs.gsfc.nasa.gov/4720) and Deep Star Maps, converted to cubemaps by Kelvin van Hoorn
- **How the sky, moon and stars are drawn:** based on the [Godot skybox tutorial](https://kelvinvanhoorn.com/tutorials/godot_skybox_shader/) by Kelvin van Hoorn

## License

This project is licensed under the MIT License – see the [LICENSE](LICENSE) file for details. The parts made by others are listed in [THIRD_PARTY_LICENSES.md](addons/Dynamic%20Weather/THIRD_PARTY_LICENSES.md).

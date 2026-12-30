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
- **Customisable** – every visual parameter exposed in the Inspector with tooltips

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

Every cloud type has its own Inspector section with parameters like:

- Coverage speed, precipitation darkening, edge softness
- Wind speed & direction
- Puff scale, contrast, warp strength
- … and many more – all documented with tooltips.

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

## Credits

- **Rain and thunder sounds:** Alex Maina (prod Pro)
- **Icon:** Rainny Pryce
- **Moon and star pictures:** NASA's Scientific Visualization Studio, from the [CGI Moon Kit](https://svs.gsfc.nasa.gov/4720) and Deep Star Maps, converted to cubemaps by Kelvin van Hoorn
- **How the sky, moon and stars are drawn:** based on the [Godot skybox tutorial](https://kelvinvanhoorn.com/tutorials/godot_skybox_shader/) by Kelvin van Hoorn

## License

This project is licensed under the MIT License – see the [LICENSE](LICENSE) file for details. The parts made by others are listed in [THIRD_PARTY_LICENSES.md](addons/Dynamic%20Weather/THIRD_PARTY_LICENSES.md).

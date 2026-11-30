# Effekseer scene playback

Require `garnet-effekseer-scene` and install the plugin. Each entity with an
`Effect` plays its Effekseer instance.

```crystal
world.add_plugin(Garnet::Effekseer::Scene::Plugin.new)
spark = world.spawn(Garnet::Effekseer::Scene::Effect.new(asset.instantiate(seed: 123), owned: true), transform)

world.schedule.add(:update, name: "game.despawn_effects") do |w, _|
  w.events(Garnet::Effekseer::Scene::EffectFinished) { |event| w.destroy(event.entity) }
end
```

- The `"effekseer.animate"` system runs in `PostUpdate` (pass `phase:` to
  change it). It advances every unpaused effect by the frame delta (long
  frames are simulated in one-second steps) and publishes its drawing as
  `Graphics::Components::Picture`.
- When an effect ends, its empty frame is published once, the component's
  `finished?` becomes true and `EffectFinished(entity)` is emitted.
- With `owned: true`, removing the component or destroying the entity closes
  the instance (an observer). Borrowed instances stay with their caller.
- `instance.stop(drain: true)` stops emission while existing particles
  finish. `instance.pause`, `resume` and `seek(time)` work as for other
  players; seeking backward replays the effect from its seed.

The Picture keeps the captured geometry and textures alive independently of
the simulation. Create, advance, snapshot and close instances on their owner
thread. For manual publication call
`Garnet::Effekseer::Scene.sync(actor, instance.snapshot)`.

`Binding.new(actor, instance)` with `binding.install(schedule)` still works
but is deprecated; its `advance` takes a `Time::Span`.

## Shared player contract

Spine instances, Lottie players, Effekseer instances and Model players share
one playback shape:

| Method | Meaning |
| --- | --- |
| `advance(delta : Time::Span)` | Moves the playhead unless paused. `Float32` seconds overloads are deprecated. |
| `paused?`, `pause`, `resume` | Every player starts unpaused. |
| `seek(time : Time::Span)` | Moves the playhead without reporting events. |
| `play(name, loop: false)` | Plays once unless `loop: true` (Spine and Model clips). |

Durations such as Spine mixes and queue delays and Model fades are also
`Time::Span`.

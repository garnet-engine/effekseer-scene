require "garnet-effekseer"
require "garnet-scene"

module Garnet::Effekseer::Scene
  # Publishes *frame* as the entity's `Graphics::Components::Picture`.
  def self.sync(entity : Entity, frame : Frame) : Nil
    entity << Graphics::Components::Picture.new(frame.drawing)
  end

  # Plays an Effekseer instance on an entity. See `Plugin`.
  #
  # With *owned*, removing the component or destroying the entity closes the
  # instance. `finished?` is set by the plugin once the effect ends.
  struct Effect < Garnet::Component
    getter instance : Instance
    # Whether the plugin closes the instance when the component goes away.
    getter? owned : Bool
    # Whether the effect has ended and its final (empty) frame was published.
    getter? finished : Bool

    def initialize(@instance : Instance, *, @owned : Bool = false, @finished : Bool = false)
    end
  end

  # World event emitted once when an `Effect` ends.
  record EffectFinished, entity : Garnet::Entity

  # Plays every `Effect` entity in a world.
  #
  # ```
  # world.add_plugin(Garnet::Effekseer::Scene::Plugin.new)
  # world.spawn(Garnet::Effekseer::Scene::Effect.new(asset.instantiate, owned: true), transform)
  # ```
  #
  # The `"effekseer.animate"` system runs in `PostUpdate` (configurable). It
  # advances unpaused effects by the frame delta, publishes their drawing,
  # and emits `EffectFinished` once per effect. Destroy the entity on that
  # event to despawn one-shot effects.
  class Plugin
    include Garnet::Plugin

    def initialize(*, @phase : Garnet::Schedule::Phase = :post_update, @order : Int32 = 0)
    end

    def build(world : Garnet::World) : Nil
      world.on_add(Effect) { |entity, effect| Scene.sync(entity, effect.instance.snapshot) unless effect.instance.closed? }
      world.on_remove(Effect) { |_, effect| release(effect) }
      world.query(Effect) { |entity, effect| Scene.sync(entity, effect.instance.snapshot) unless effect.instance.closed? }
      world.schedule.add(@phase, @order, name: "effekseer.animate") { |w, seconds| animate(w, seconds) }
    end

    # Advances and publishes every unpaused, unfinished effect by *seconds*.
    def animate(world : Garnet::World, seconds : Float32) : Nil
      delta = seconds.to_f64.seconds
      world.query(Garnet::Mut(Effect)) do |entity, effect|
        next if effect.finished?
        instance = effect.instance
        next if instance.closed? || instance.paused?
        instance.advance(delta) if instance.alive?
        Scene.sync(entity, instance.snapshot)
        unless instance.alive?
          effect.value = effect.value.copy_with(finished: true)
          world.emit(EffectFinished.new(entity))
        end
      end
    end

    private def release(effect : Effect) : Nil
      effect.instance.close if effect.owned? && !effect.instance.closed?
    end

    def close(world : Garnet::World) : Nil
      world.query(Effect) { |_, effect| release(effect) }
    end
  end

  # Drives one borrowed instance for one entity. The caller closes it on its owner thread.
  #
  # DEPRECATED: Add an `Effect` component and install `Plugin` instead.
  class Binding
    # Holds the effect in addition to `Instance#paused?`.
    property? paused = false
    @finished = false

    def initialize(@entity : Entity, @instance : Instance)
      publish
    end

    # Publishes the instance's current frame.
    def publish : Nil
      Scene.sync(@entity, @instance.snapshot)
      @finished = !@instance.alive?
    end

    # Advances by *delta* and publishes until the effect finishes.
    def advance(delta : Time::Span) : Nil
      return if paused? || @entity.dead? || @instance.closed? || @finished
      @instance.advance(delta)
      publish
    end

    @[Deprecated("Pass the delta as a `Time::Span`.")]
    def advance(seconds : Float32) : Nil
      advance(seconds.to_f64.seconds)
    end

    # Stops the effect and publishes. With *drain*, particles finish first.
    def stop(*, drain = false) : Nil
      @instance.stop(drain)
      publish
    end

    # Registers a system advancing this binding.
    def install(schedule : Schedule, phase : Schedule::Phase = :update, order : Int32 = 0)
      schedule.add(phase, order) { |_, seconds| advance(seconds.to_f64.seconds) }
    end
  end
end

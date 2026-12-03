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
  #
  # The optional fields drive the instance from scene data. `nil` leaves that
  # control to code that holds the instance. Each frame, before advancing,
  # the plugin compares every set field with the instance's current value and
  # pushes only the ones that differ, so a field always wins over a direct
  # change to the instance:
  #
  # - *dynamic_inputs*: all four Effekseer dynamic inputs;
  # - *color*: tint multiplied into every particle;
  # - *speed*: playback rate (`1` is normal);
  # - *visible*: whether the drawing is published (simulation continues);
  # - *paused*: holds the effect (`Instance#pause`/`#resume`);
  # - *target*: homing target location in the effect's space;
  # - *layer*: Effekseer layer, reported as `Frame#layer`.
  #
  # Triggers are events, so they are counters: raise `trigger_counts[i]` (or
  # use `#with_trigger`) and the plugin sends trigger *i* once per increment.
  struct Effect < Garnet::Component
    alias TriggerCounts = StaticArray(UInt32, 4)

    getter instance : Instance
    # Whether the plugin closes the instance when the component goes away.
    getter? owned : Bool
    # Whether the effect has ended and its final (empty) frame was published.
    getter? finished : Bool
    getter dynamic_inputs : DynamicInputs?
    getter color : Garnet::Color?
    getter speed : Float32?
    getter visible : Bool?
    getter paused : Bool?
    getter target : Garnet::Math::Vec3?
    getter layer : Int32?
    # Requested sends per trigger index.
    getter trigger_counts : TriggerCounts
    # Sends per trigger index the plugin has made.
    getter sent_triggers : TriggerCounts = TriggerCounts.new(0_u32)

    def initialize(@instance : Instance, *, @owned : Bool = false, @finished : Bool = false,
                   @dynamic_inputs : DynamicInputs? = nil, @color : Garnet::Color? = nil,
                   @speed : Float32? = nil, @visible : Bool? = nil, @paused : Bool? = nil,
                   @target : Garnet::Math::Vec3? = nil, @layer : Int32? = nil,
                   @trigger_counts : TriggerCounts = TriggerCounts.new(0_u32))
      if (speed = @speed) && !(speed.finite? && speed >= 0)
        raise ArgumentError.new("Effekseer speed must be finite and nonnegative")
      end
      if (layer = @layer) && !(0 <= layer < LAYER_COUNT)
        raise ArgumentError.new("Effekseer layer must be in 0...#{LAYER_COUNT}")
      end
      if (inputs = @dynamic_inputs) && !inputs.all?(&.finite?)
        raise ArgumentError.new("Effekseer dynamic inputs must be finite")
      end
    end

    # Returns a copy that asks the plugin to send trigger *index* once more.
    def with_trigger(index : Int32) : Effect
      raise ArgumentError.new("Effekseer trigger index must be in 0...#{TRIGGER_COUNT}") unless 0 <= index < TRIGGER_COUNT
      counts = trigger_counts
      counts[index] &+= 1
      copy_with(trigger_counts: counts)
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
      world.on_add(Effect) { |entity, effect| publish_initial(entity, effect) }
      world.on_remove(Effect) { |_, effect| release(effect) }
      world.query(Effect) { |entity, effect| publish_initial(entity, effect) }
      world.schedule.add(@phase, @order, name: "effekseer.animate") { |w, seconds| animate(w, seconds) }
    end

    # Pushes changed control fields and pending triggers, then advances and
    # publishes every unpaused, unfinished effect by *seconds*.
    def animate(world : Garnet::World, seconds : Float32) : Nil
      delta = seconds.to_f64.seconds
      world.query(Garnet::Mut(Effect)) do |entity, effect|
        next if effect.finished?
        instance = effect.instance
        next if instance.closed?
        Plugin.push(effect.value)
        sent = Plugin.send_triggers(effect.value)
        effect.value = effect.value.copy_with(sent_triggers: sent) unless sent == effect.value.sent_triggers
        next if instance.paused?
        instance.advance(delta) if instance.alive?
        Scene.sync(entity, instance.snapshot)
        unless instance.alive?
          effect.value = effect.value.copy_with(finished: true)
          world.emit(EffectFinished.new(entity))
        end
      end
    end

    # Pushes each set control field of *effect* that differs from its
    # instance's current value.
    def self.push(effect : Effect) : Nil
      push_values(effect)
      push_flags(effect)
    end

    private def self.push_values(effect : Effect) : Nil
      instance = effect.instance
      if (inputs = effect.dynamic_inputs) && inputs != instance.dynamic_inputs
        instance.dynamic_inputs = inputs
      end
      if (color = effect.color) && color != instance.color
        instance.color = color
      end
      if (speed = effect.speed) && speed != instance.speed
        instance.speed = speed
      end
      if (target = effect.target) && target != instance.target
        instance.target = target
      end
    end

    private def self.push_flags(effect : Effect) : Nil
      instance = effect.instance
      visible = effect.visible
      instance.visible = visible unless visible.nil? || visible == instance.visible?
      paused = effect.paused
      unless paused.nil? || paused == instance.paused?
        paused ? instance.pause : instance.resume
      end
      if (layer = effect.layer) && layer != instance.layer
        instance.layer = layer
      end
    end

    # Sends each trigger requested since the last call and returns the new
    # sent counts. Requests on an ended effect are dropped, and a count that
    # went down is taken as a reset without sending.
    def self.send_triggers(effect : Effect) : Effect::TriggerCounts
      sent = effect.sent_triggers
      requested = effect.trigger_counts
      TRIGGER_COUNT.times do |index|
        if requested[index] > sent[index]
          # Effekseer counts at most 255 pending sends per trigger.
          {requested[index] - sent[index], 255_u32}.min.times { effect.instance.send_trigger(index) }
        end
        sent[index] = requested[index]
      end
      sent
    end

    private def publish_initial(entity : Entity, effect : Effect) : Nil
      return if effect.instance.closed?
      Plugin.push(effect)
      Scene.sync(entity, effect.instance.snapshot)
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

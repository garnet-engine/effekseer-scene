require "spec"
require "../src/garnet-effekseer-scene"

private alias ES = Garnet::Effekseer::Scene

private def fixture(name : String) : Bytes
  paths = {"#{__DIR__}/../lib/garnet-effekseer/spec/fixtures/#{name}", "#{__DIR__}/../../effekseer/spec/fixtures/#{name}"}
  File.read(paths.find { |path| File.exists?(path) } || paths.last).to_slice
end

private def dynamic_asset : Garnet::Effekseer::Asset
  Garnet::Effekseer::Asset.new(fixture("dynamic_inputs.efkefc"))
end

private def laser_asset : Garnet::Effekseer::Asset
  Garnet::Effekseer::Asset.new(fixture("TriggerLaser.efkefc")) { Garnet::Graphics::Drawing.white }
end

private def world : Garnet::World
  Garnet::World.new.tap(&.add_plugin(ES::Plugin.new))
end

private def frames(world : Garnet::World, count : Int32) : Nil
  count.times { world.frame(1_f32 / 60) }
end

private def inputs(*values : Float32) : Garnet::Effekseer::DynamicInputs
  result = Garnet::Effekseer::DynamicInputs.new(0_f32)
  values.each_with_index { |value, index| result[index] = value }
  result
end

describe "Effekseer scene controls" do
  it "pushes dynamic inputs before the effect's first update" do
    w = world
    entity = w.spawn(ES::Effect.new(dynamic_asset.instantiate, owned: true, dynamic_inputs: inputs(5_f32)))
    entity[ES::Effect].instance.dynamic_input(0).should eq(5_f32)
    frames(w, 10)
    entity[ES::Effect].instance.snapshot.particles.size.should eq(5)
  ensure
    w.try &.close
  end

  it "pushes only changed fields and re-asserts them over direct instance changes" do
    w = world
    instance = dynamic_asset.instantiate
    entity = w.spawn(ES::Effect.new(instance, owned: true, speed: 2_f32, layer: 3))
    instance.speed.should eq(2_f32)
    instance.layer.should eq(3)
    instance.color.should eq(Garnet::Color::WHITE) # unset fields stay with the instance

    instance.speed = 1_f32
    instance.color = Garnet::Color.rgb(255, 0, 0)
    frames(w, 1)
    instance.speed.should eq(2_f32)
    instance.color.should eq(Garnet::Color.rgb(255, 0, 0))

    tint = Garnet::Color.rgb(0, 0, 255)
    target = Garnet::Math::Vec3.new(1, 2, 3)
    entity.mut(ES::Effect).value = entity[ES::Effect].copy_with(
      dynamic_inputs: inputs(1_f32, 2_f32, 3_f32, 4_f32), color: tint, target: target, layer: 7)
    frames(w, 1)
    instance.dynamic_inputs.should eq(inputs(1_f32, 2_f32, 3_f32, 4_f32))
    instance.color.should eq(tint)
    instance.target.should eq(target)
    instance.layer.should eq(7)
    entity[Garnet::Graphics::Components::Picture].drawing.should_not be_empty
  ensure
    w.try &.close
  end

  it "hides the published drawing and holds a paused effect" do
    w = world
    instance = dynamic_asset.instantiate
    entity = w.spawn(ES::Effect.new(instance, owned: true, visible: false))
    frames(w, 3)
    instance.visible?.should be_false
    entity[Garnet::Graphics::Components::Picture].drawing.should be_empty
    instance.snapshot.particles.should be_empty

    entity.mut(ES::Effect).value = entity[ES::Effect].copy_with(visible: true, paused: true)
    time = instance.time
    frames(w, 3)
    instance.paused?.should be_true
    instance.time.should eq(time)

    entity.mut(ES::Effect).value = entity[ES::Effect].copy_with(paused: false)
    frames(w, 1)
    instance.paused?.should be_false
    instance.time.should be > time
    entity[Garnet::Graphics::Components::Picture].drawing.should_not be_empty
  ensure
    w.try &.close
  end

  it "sends each requested trigger once" do
    w = world
    asset = laser_asset
    quiet = w.spawn(ES::Effect.new(asset.instantiate(seed: 4), owned: true))
    fired = w.spawn(ES::Effect.new(asset.instantiate(seed: 4), owned: true))
    frames(w, 30)
    fired.mut(ES::Effect).value = fired[ES::Effect].with_trigger(0)
    frames(w, 1)
    fired[ES::Effect].sent_triggers.should eq(StaticArray[1_u32, 0_u32, 0_u32, 0_u32])
    frames(w, 29)
    fired[ES::Effect].sent_triggers[0].should eq(1_u32)
    fired[ES::Effect].instance.snapshot.particles.should_not eq(quiet[ES::Effect].instance.snapshot.particles)

    reset = ES::Effect::TriggerCounts.new(0_u32)
    fired.mut(ES::Effect).value = fired[ES::Effect].copy_with(trigger_counts: reset)
    frames(w, 1)
    fired[ES::Effect].sent_triggers.should eq(reset)
  ensure
    w.try &.close
  end

  it "validates control fields" do
    instance = dynamic_asset.instantiate
    begin
      expect_raises(ArgumentError, "speed") { ES::Effect.new(instance, speed: -1_f32) }
      expect_raises(ArgumentError, "layer") { ES::Effect.new(instance, layer: 32) }
      expect_raises(ArgumentError, "finite") { ES::Effect.new(instance, dynamic_inputs: inputs(Float32::NAN)) }
      expect_raises(ArgumentError, "trigger") { ES::Effect.new(instance).with_trigger(4) }
    ensure
      instance.close
    end
  end
end

require "spec"
require "../src/garnet-effekseer-scene"

it "drains a borrowed effect through completion and retains its copied drawing after close" do
  world = Garnet::World.new
  actor = world.create
  effect = Garnet::Effekseer::Asset.new(File.read(["#{__DIR__}/../lib/garnet-effekseer/spec/fixtures/square_r.efkefc", "#{__DIR__}/../../effekseer/spec/fixtures/square_r.efkefc"].find { |path| File.exists?(path) } || "#{__DIR__}/../../effekseer/spec/fixtures/square_r.efkefc").to_slice).instantiate
  begin
    binding = Garnet::Effekseer::Scene::Binding.new(actor, effect)
    binding.install(world.schedule)
    world.schedule.advance(0.25_f32)
    retained = actor[Garnet::Graphics::Components::Picture].drawing
    binding.stop(drain: true)
    actor[Garnet::Graphics::Components::Picture].drawing.should_not be_empty
    binding.paused = true
    world.schedule.advance(0.25_f32)
    effect.alive?.should be_true
    binding.paused = false
    120.times { world.schedule.advance(0.25_f32) }
    effect.alive?.should be_false
    actor[Garnet::Graphics::Components::Picture].drawing.should be_empty
  ensure
    effect.close
  end
  retained.not_nil!.should_not be_empty
end

it "clears an immediate stop and leaves teardown to the instance owner" do
  world = Garnet::World.new
  actor = world.create
  instance = Garnet::Effekseer::Asset.new(File.read(["#{__DIR__}/../lib/garnet-effekseer/spec/fixtures/square_r.efkefc", "#{__DIR__}/../../effekseer/spec/fixtures/square_r.efkefc"].find { |path| File.exists?(path) } || "#{__DIR__}/../../effekseer/spec/fixtures/square_r.efkefc").to_slice).instantiate
  begin
    binding = Garnet::Effekseer::Scene::Binding.new(actor, instance)
    binding.install(world.schedule)
    binding.advance(0.25_f32)
    retained = actor[Garnet::Graphics::Components::Picture].drawing
    binding.stop
    actor[Garnet::Graphics::Components::Picture].drawing.should be_empty
    instance.alive?.should be_false
    world.destroy(actor)
    world.schedule.advance(0.25_f32)
    instance.closed?.should be_false
    instance.close
    retained.should_not be_empty
  ensure
    instance.close
  end
end

it "publishes the terminal picture when the instance owner stops between ticks" do
  actor = Garnet::Entity.new
  instance = Garnet::Effekseer::Asset.new(File.read(["#{__DIR__}/../lib/garnet-effekseer/spec/fixtures/square_r.efkefc", "#{__DIR__}/../../effekseer/spec/fixtures/square_r.efkefc"].find { |path| File.exists?(path) } || "#{__DIR__}/../../effekseer/spec/fixtures/square_r.efkefc").to_slice).instantiate
  begin
    binding = Garnet::Effekseer::Scene::Binding.new(actor, instance)
    binding.advance(0.25_f32)
    actor[Garnet::Graphics::Components::Picture].drawing.should_not be_empty
    instance.stop
    binding.advance(0.25_f32)
    actor[Garnet::Graphics::Components::Picture].drawing.should be_empty
  ensure
    instance.close
  end
end

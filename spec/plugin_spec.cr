require "spec"
require "../src/garnet-effekseer-scene"

describe Garnet::Effekseer::Scene::Plugin do
  it "plays every Effect, emits EffectFinished once and closes owned instances" do
    asset = Garnet::Effekseer::Asset.new(File.read(["#{__DIR__}/../lib/garnet-effekseer/spec/fixtures/square_r.efkefc", "#{__DIR__}/../../effekseer/spec/fixtures/square_r.efkefc"].find { |path| File.exists?(path) } || "#{__DIR__}/../../effekseer/spec/fixtures/square_r.efkefc").to_slice)
    world = Garnet::World.new
    world.add_plugin(Garnet::Effekseer::Scene::Plugin.new)
    owned = asset.instantiate
    borrowed = asset.instantiate
    begin
      spark = world.spawn(Garnet::Effekseer::Scene::Effect.new(owned, owned: true))
      world.spawn(Garnet::Effekseer::Scene::Effect.new(borrowed))
      borrowed.pause
      finished = [] of Garnet::Entity
      world.schedule.add(:render, name: "test.finished") do |w, _|
        w.events(Garnet::Effekseer::Scene::EffectFinished) { |event| finished << event.entity }
      end
      world.frame(0.25_f32)
      spark[Garnet::Graphics::Components::Picture].drawing.should_not be_empty
      owned.time.should eq(0.25.seconds)
      borrowed.time.should eq(Time::Span.zero)
      owned.stop
      2.times { world.frame(0.25_f32) }
      finished.should eq([spark])
      spark[Garnet::Effekseer::Scene::Effect].finished?.should be_true
      spark[Garnet::Graphics::Components::Picture].drawing.should be_empty
      world.destroy(spark)
      world.frame(0_f32)
      owned.closed?.should be_true
      world.close
      borrowed.closed?.should be_false
    ensure
      owned.close
      borrowed.close
    end
  end
end

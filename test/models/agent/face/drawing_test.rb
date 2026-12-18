require "test_helper"

class Agent::Face::DrawingTest < ActiveSupport::TestCase
  test "the sprite is drawn from the cell art and holds every frame" do
    sprite = Rails.root.join("app/assets/images/agent_faces.svg").read

    assert_equal Agent::Face::Drawing.sprite, sprite, "run bin/rails agent_faces:sprite"
    Agent::Face::Drawing::FRAMES.keys.each do |state|
      Agent::Face.reel(state, wide: true).each { assert_includes sprite, %(<symbol id="#{it}") }
    end
  end
end

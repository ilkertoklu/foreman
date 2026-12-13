namespace :agent_faces do
  desc "Draw the agent faces' sprite from their cell art"
  task sprite: :environment do
    Rails.root.join("app/assets/images/agent_faces.svg").write(Agent::Face::Drawing.sprite)
  end
end

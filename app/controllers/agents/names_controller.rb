class Agents::NamesController < ApplicationController
  include AgentScoped

  def edit
  end

  def update
    render :edit, status: :unprocessable_content unless @agent.update(params.expect(agent: [ :name ]))
  end
end

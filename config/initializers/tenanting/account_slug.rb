module AccountSlug
  PATTERN = /(\d{7,})/
  PATH_INFO_MATCH = /\A(\/#{PATTERN})(?=\/|\z)/

  def self.for(account)
    "/#{account.external_id}"
  end

  class Extractor
    def initialize(app)
      @app = app
    end

    def call(env)
      request = ActionDispatch::Request.new(env)

      if request.path_info =~ PATH_INFO_MATCH
        request.engine_script_name = request.script_name = $1
        request.path_info = $'.empty? ? "/" : $'
        external_id = $2.to_i
      end

      if external_id
        Current.with(account: Account.find_by(external_id: external_id)) { @app.call(env) }
      else
        Current.with(account: nil) { @app.call(env) }
      end
    end
  end
end

Rails.application.config.middleware.insert_after Rack::TempfileReaper, AccountSlug::Extractor

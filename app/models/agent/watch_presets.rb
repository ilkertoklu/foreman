module Agent::WatchPresets
  extend ActiveSupport::Concern

  WATCH_PRESETS = {
    "gmail" => {
      name: "New email in Gmail", integration: "gmail", tool: "search_threads", summary: "When a new email arrives in Gmail",
      inputs: { "gmail_query" => { label: "Only emails matching this search", example: "e.g. from:accounting@supplier.example has:attachment",
                         hint: "Use Gmail’s search words. Leave it empty for every new email in the inbox." } }
    },
    "google_drive" => {
      name: "New file in a Drive folder", integration: "google_drive", tool: "search_files", summary: "When a file is added to a Drive folder",
      inputs: { "drive_folder" => { label: "Folder link", example: "https://drive.google.com/drive/folders/…", required: true } }
    },
    "jira" => {
      name: "New issue in Jira", integration: "atlassian", tool: "searchJiraIssuesUsingJql", summary: "When a new issue is opened in Jira",
      inputs: { "jira_site" => { label: "Jira site", example: "company.atlassian.net", required: true },
                "jira_project" => { label: "Project key", example: "e.g. SUPPORT", hint: "Leave it empty for every project." } }
    },
    "gitlab_mr" => {
      name: "New merge request in GitLab", integration: "gitlab", tool: "list_merge_requests", summary: "When a new merge request is opened in GitLab",
      inputs: { "gitlab_project" => { label: "Project path", example: "group/project or the project’s link", required: true },
                "gitlab_target_branch" => { label: "Target branch", example: "e.g. main", hint: "Leave it empty for every branch." } }
    }
  }.freeze

  WATCH_PRESET_INPUTS = WATCH_PRESETS.values.flat_map { it[:inputs].keys }.freeze

  included do
    store_accessor :watch, :preset, :preset_inputs, prefix: :watch

    validates :watch_preset, inclusion: { in: WATCH_PRESETS.keys }, allow_blank: true, if: :triggered_by_watch?, on: %i[ create update ]
    before_validation :keep_preset_inputs_as_plain_hash, if: :watch_preset_inputs
    before_validation :apply_watch_preset, if: :watches_preset?, on: %i[ create update ]
  end

  def watches_preset?
    triggered_by_watch? && WATCH_PRESETS.key?(watch_preset)
  end

  def trigger_choice
    watches_preset? ? watch_preset : trigger
  end

  def preselected_trigger_choice
    trigger_choice unless new_record? && triggered_by_manual? && instructions.blank?
  end

  def trigger_choice=(choice)
    if WATCH_PRESETS.key?(choice)
      self.trigger, self.watch_preset = "watch", choice
    else
      self.trigger = choice
      self.watch_preset = nil if triggered_by_watch?
    end
  end

  def watch_preset_input(key)
    watch_preset_inputs.to_h[key.to_s]
  end

  def watch_preset_connection(preset = watch_preset)
    creator.available_connections.find_by(integration_key: WATCH_PRESETS.dig(preset, :integration)) if preset.present?
  end

  private
    def watch_preset_shortfalls
      preset = WATCH_PRESETS.fetch(watch_preset)
      missing_inputs = preset[:inputs].select { |key, input| input[:required] && watch_preset_input(key).blank? }.values

      [ ("needs #{Integration.find(preset[:integration]).name} connected first on the Connections page" if watch_connection_id.blank?),
        *missing_inputs.map { "needs “#{it[:label]}” filled in" },
        ("needs a folder link it can recognize" if watches_drive_folder? && watch_preset_input("drive_folder").present? && drive_folder_id.nil?),
        ("needs the project path in group/project form" if watches_merge_requests? && watch_preset_input("gitlab_project").present? && gitlab_project.nil?) ].compact
    end

    def fit_watch_arguments_to(tool)
      inputs = watch_connection.tool_inputs(tool)
      self.watch_arguments = watch_arguments.slice(*inputs) if inputs.any?
    end

    def aims_at_watched_branch?(text)
      branch = watch_preset_input("gitlab_target_branch") if watches_merge_requests?
      return true if branch.blank?

      merge_request = JSON.parse(text) rescue nil
      merge_request.is_a?(Hash) ? merge_request.values_at("targetBranch", "target_branch").include?(branch) : text.include?(branch)
    end

    def watches_merge_requests?
      triggered_by_watch? && watch_preset == "gitlab_mr"
    end

    def watches_drive_folder?
      triggered_by_watch? && watch_preset == "google_drive"
    end

    def keep_preset_inputs_as_plain_hash
      self.watch_preset_inputs = watch_preset_inputs.to_h.to_hash.compact_blank.presence
    end

    def apply_watch_preset
      preset = WATCH_PRESETS.fetch(watch_preset)
      self.watch_preset_inputs = watch_preset_inputs.to_h.slice(*preset[:inputs].keys).transform_values { it.to_s.strip }.compact_blank.presence
      self.watch_connection = watch_preset_connection
      self.watch_tool = preset[:tool]
      self.watch_arguments = preset_arguments
    end

    def preset_arguments
      case watch_preset
      when "gmail" then { "query" => [ "in:inbox", watch_preset_input("gmail_query") ].compact_blank.join(" "), "pageSize" => 20 }
      when "google_drive" then { "query" => "parentId = '#{drive_folder_id}'", "pageSize" => 25, "excludeContentSnippets" => true }
      when "jira" then { "cloudId" => jira_site, "jql" => jira_query, "maxResults" => 25 }
      when "gitlab_mr" then { "project_id" => gitlab_project, "state" => "opened", "first" => 25 }
      end
    end

    def drive_folder_id
      input = watch_preset_input("drive_folder").to_s
      input[%r{/folders/([\w-]+)}, 1] || input[/[?&]id=([\w-]+)/, 1] || input[/\A[\w-]+\z/]
    end

    def jira_site
      watch_preset_input("jira_site").to_s.sub(%r{\Ahttps?://}, "").split("/").first
    end

    def jira_query
      project = watch_preset_input("jira_project").to_s.upcase
      "#{"project = \"#{project}\" AND " if project.match?(/\A[A-Z][A-Z0-9_]*\z/)}created >= -7d ORDER BY created DESC"
    end

    def gitlab_project
      path = watch_preset_input("gitlab_project").to_s.sub(%r{\Ahttps?://[^/]+/}, "").sub(%r{/-/.*|[?#].*}, "").delete_suffix("/").delete_suffix(".git")
      path if path.match?(%r{\A[\w.-]+(/[\w.-]+)+\z})
    end
end

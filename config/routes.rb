Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check
  resource :manifest, only: :show, as: :pwa_manifest
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  get "/", to: "landings#show", as: :landing, constraints: ->(request) { request.script_name.blank? }
  resource :session, only: %i[ new create destroy ] do
    scope module: :sessions do
      resource :magic_link, only: %i[ show create ]
      resource :microsoft_sign_in, path: "microsoft", only: %i[ show create ]
      resource :google_sign_in, path: "google", only: %i[ show create ]
      resource :menu, only: :show
    end
  end
  resource :signup, only: %i[ new create ]
  resource :join, only: %i[ show create ], path: "join/:join_code"
  resource :connections_callback, path: "connections/callback", only: :show, controller: "connections/callbacks"
  resource :agent_webhook, path: "hooks/:token", only: :create, controller: "agents/webhooks"
  resource :teams_messages, path: "teams/messages", only: :create, controller: "teams/messages"
  resource :teams_place_callback, path: "teams/callback", only: :show, controller: "teams/callbacks"
  resource :whatsapp_messages, path: "whatsapp/messages", only: %i[ show create ], controller: "whatsapp/messages"
  resource :push_subscription_renewal, path: "push_subscriptions/renewal", only: :create, controller: "push_subscriptions/renewals"

  resource :account, only: %i[ edit update destroy ] do
    scope module: :account do
      resource :join_code, only: :update
      resource :instructions, only: :update
      resource :default_model, only: :update
      resources :document_templates, only: %i[ create destroy ]
      resource :apps, only: :show
      resource :teams_place, only: %i[ create update destroy ] do
        resources :channels, only: %i[ new create destroy ], module: :teams_places
      end
    end
  end
  resource :profile, only: %i[ show edit update ] do
    scope module: :profiles do
      resource :security, only: :show
      resource :notifications, only: %i[ show update ]
      resource :shortcuts, only: :update
      resource :theme, only: :update
      resource :assistant, only: :show
      resource :instructions, only: :update
      resources :sessions, only: :destroy
      resource :other_sessions, only: :destroy
      resource :phone, only: %i[ create destroy ]
      resources :memories, only: :destroy
      resource :all_memories, only: :destroy
      resource :push_subscription, only: %i[ create destroy ]
      resources :document_templates, only: %i[ create destroy ]
    end
  end
  namespace :users do
    resources :invitations, only: :create
    resources :guest_invitations, only: :create
  end
  resources :users, only: %i[ index destroy ] do
    scope module: :users do
      resource :ownership, only: %i[ create destroy ]
      resource :membership, only: :create
    end
  end
  resources :document_templates, only: :show

  constraints ->(_) { Foreman.billing? } do
    resource :billing, only: :show do
      scope module: :billing do
        resource :top_up, only: :create
        resources :plan_purchases, only: :create
        resources :purchases, only: [] do
          resource :simulation, only: %i[ show create ] if Rails.env.local?
        end
        resource :subscription, only: :destroy
      end
    end
  end

  resources :connections, only: %i[ index create destroy ] do
    scope module: :connections do
      resource :reconnection, only: :create
      resources :read_tools, only: :index
    end
  end

  namespace :agents do
    resource :draft, only: :create
    resources :trials, only: :create
    resources :recipes, only: :index do
      scope module: :recipes do
        resource :setup, only: %i[ new create ]
        resource :draft, only: :create
        resource :agent, only: %i[ new create ]
        resource :trial, only: :create
      end
    end
    resources :proposals, only: [] do
      scope module: :proposals do
        resource :adoption, only: %i[ new create ]
        resource :trial, only: :create
      end
    end
  end

  resource :first_agent, only: %i[ show create destroy ]
  resource :jump_panel, only: :show

  resources :agents do
    scope module: :agents do
      resources :runs, only: :create
      resources :chats, only: :create
      resource :name, only: %i[ edit update ]
      resource :project, only: %i[ edit update ]
      resource :pause, only: %i[ create destroy ]
      resource :pin, only: %i[ create destroy ]
      resource :handover, only: :create
      resource :token, only: :update
      resource :keepers, only: :update
      resource :teams_answer, only: %i[ create destroy ]
    end
  end

  resources :projects do
    scope module: :projects do
      resource :instructions, only: %i[ show update ]
      resources :document_templates, only: %i[ create destroy ]
    end
  end

  namespace :decisions do
    resource :preview, only: :show
  end
  resources :decisions, only: :index do
    resource :snooze, only: :create, module: :decisions
  end

  resources :chats, only: %i[ index new create show destroy ] do
    scope module: :chats do
      resources :messages, only: :create do
        scope module: :messages do
          resource :feedback, only: %i[ create destroy ]
          resource :retry, only: :create
        end
      end
      resources :queued_messages, only: :destroy
      resources :attachments, only: :show
      resource :title, only: %i[ edit update ]
      resource :project, only: %i[ edit update ]
      resource :pin, only: %i[ create destroy ]
      resource :archival, only: %i[ create destroy ]
      resource :guest_share, only: %i[ create destroy ]
      resource :details, only: :show
      resource :preview, only: :show
      resources :side_chats, only: %i[ index new create ]
      resource :cancellation, only: :create
      resources :forks, only: :create
      resource :permissions, only: :update
      resource :allowed_tools, only: :destroy
      resources :tool_calls, only: [] do
        resource :approval, only: :create
        resource :denial, only: :create
        resource :answer, only: :create
      end
    end
  end

  resource :styleguide, only: :show unless Rails.env.production?

  root "chats#new"
end

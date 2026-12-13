Rails.application.server { ResumeInterruptedChatsJob.perform_later(boot: true) }

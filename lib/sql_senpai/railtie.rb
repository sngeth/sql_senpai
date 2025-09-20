module SqlSenpai
  class Railtie < Rails::Railtie
    config.sql_senpai = ActiveSupport::OrderedOptions.new

    initializer "sql_senpai.configure_rails_initialization" do |app|
      # Auto-configure middleware in development and test environments
      if SqlSenpai.configuration.enabled
        app.middleware.use SqlSenpai::Middleware
      end
    end

    rake_tasks do
      namespace :sql_senpai do
        desc "Analyze database indexes for inefficiencies"
        task analyze: :environment do
          puts "Analyzing database indexes..."
          # This would contain analysis logic for rake task usage
        end
      end
    end
  end
end
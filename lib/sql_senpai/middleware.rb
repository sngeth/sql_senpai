module SqlSenpai
  class Middleware
    def initialize(app)
      @app = app
    end

    def call(env)
      # Set up query monitoring for this request
      setup_query_monitoring

      @app.call(env)
    ensure
      # Clean up any per-request state
      cleanup_query_monitoring
    end

    private

    def setup_query_monitoring
      return unless SqlSenpai.configuration.enabled

      # Subscribe to ActiveRecord SQL events
      @subscription = ActiveSupport::Notifications.subscribe('sql.active_record') do |name, start, finish, id, payload|
        handle_sql_event(name, start, finish, id, payload)
      end
    end

    def cleanup_query_monitoring
      if @subscription
        ActiveSupport::Notifications.unsubscribe(@subscription)
        @subscription = nil
      end
    end

    def handle_sql_event(name, start, finish, id, payload)
      # Filter out non-query operations
      return unless payload[:name] =~ /Load|Exists|Count|Find/
      return if payload[:name] =~ /SCHEMA|EXPLAIN|Cache/

      sql = payload[:sql]
      return unless sql

      # Skip DDL and other non-SELECT operations
      return unless sql.strip.upcase.start_with?('SELECT')

      model_class = extract_model_class(payload)
      return unless model_class

      # Analyze the query
      violations = QueryAnalyzer.new.analyze(sql, model_class)
      explain_data = ExplainAnalyzer.new.analyze_execution_plan(sql, payload[:connection])

      # Check if this is a problematic query
      if should_report_violation?(violations, explain_data)
        SqlSenpai.notify_violation(sql, violations, explain_data)
      end
    end

    def extract_model_class(payload)
      # Try to extract model class from the SQL or connection
      if payload[:name] && payload[:name] != 'SQL'
        # ActiveRecord queries usually have the model name in the payload name
        model_name = payload[:name].split(' ').first
        begin
          return model_name.constantize if model_name
        rescue NameError
          # Fall back to other methods
        end
      end

      # Try to extract from SQL
      if payload[:sql] =~ /FROM\s+["`]?(\w+)["`]?/i
        table_name = $1
        # Try to find the model class by table name
        ActiveRecord::Base.descendants.find { |model| model.table_name == table_name }
      end
    end

    def should_report_violation?(violations, explain_data)
      return true if violations.any?

      # Check for table scans on large tables
      if explain_data[:table_scan] && explain_data[:rows_examined]
        return explain_data[:rows_examined] > SqlSenpai.configuration.max_rows_threshold
      end

      # Check for other performance issues
      explain_data[:has_filesort] || explain_data[:has_temporary]
    end
  end
end
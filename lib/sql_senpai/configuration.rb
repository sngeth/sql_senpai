module SqlSenpai
  class Configuration
    attr_accessor :enabled,
                  :raise_on_violation,
                  :log_violations,
                  :console_output,
                  :max_rows_threshold,
                  :exclude_small_tables,
                  :small_table_threshold,
                  :ignored_patterns,
                  :notifiers,
                  :sanitize_sql_logs,
                  :show_sql_in_logs,
                  :verbose_errors,
                  :allow_explain_in_production,
                  :enable_explain_analysis

    def initialize
      @enabled = Rails.env.development? || Rails.env.test? if defined?(Rails)
      @enabled = true if @enabled.nil?

      @raise_on_violation = Rails.env.test? if defined?(Rails)
      @raise_on_violation = false if @raise_on_violation.nil?

      @log_violations = true
      @console_output = Rails.env.development? if defined?(Rails)
      @console_output = true if @console_output.nil?

      @max_rows_threshold = 10_000
      @exclude_small_tables = true
      @small_table_threshold = 100

      @ignored_patterns = [
        /SELECT 1/i,
        /SHOW TABLES/i,
        /DESCRIBE/i,
        /SELECT \* FROM schema_migrations/i,
        /SELECT \* FROM ar_internal_metadata/i
      ]

      # Security-related configurations
      @sanitize_sql_logs = true
      @show_sql_in_logs = true
      @verbose_errors = Rails.env.development? if defined?(Rails)
      @verbose_errors = false if @verbose_errors.nil?

      # EXPLAIN functionality is disabled in production by default for security
      @allow_explain_in_production = false

      # Enable EXPLAIN analysis by default (can be disabled for maximum paranoia)
      @enable_explain_analysis = true

      @notifiers = default_notifiers
    end

    private

    def default_notifiers
      notifiers = []

      if console_output
        notifiers << SqlSenpai::Notifiers::ConsoleNotifier.new
      end

      if log_violations
        notifiers << SqlSenpai::Notifiers::LogNotifier.new
      end

      if raise_on_violation
        notifiers << SqlSenpai::Notifiers::ExceptionNotifier.new
      end

      notifiers
    end
  end
end
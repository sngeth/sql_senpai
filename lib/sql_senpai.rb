require "active_record"
require "active_support"

require_relative "sql_senpai/version"
require_relative "sql_senpai/configuration"
require_relative "sql_senpai/violation"
require_relative "sql_senpai/query_analyzer"
require_relative "sql_senpai/explain_analyzer"
require_relative "sql_senpai/sql_sanitizer"
require_relative "sql_senpai/middleware"
require_relative "sql_senpai/notifiers/base_notifier"
require_relative "sql_senpai/notifiers/console_notifier"
require_relative "sql_senpai/notifiers/log_notifier"
require_relative "sql_senpai/notifiers/exception_notifier"

module SqlSenpai
  class Error < StandardError; end
  class ViolationError < Error; end

  class << self
    attr_writer :configuration
    attr_accessor :violations

    def configuration
      @configuration ||= Configuration.new
    end

    def configure
      yield(configuration)
    end

    def reset_violations
      @violations = []
    end

    def add_violation(violation)
      @violations ||= []
      @violations << violation
    end

    def notify_violation(sql, violations, explain_data)
      return unless configuration.enabled

      violations.each do |violation_data|
        violation = Violation.new(
          sql: sql,
          type: violation_data[:type],
          message: violation_data[:message],
          suggestion: violation_data[:suggestion],
          severity: violation_data[:severity],
          metadata: violation_data.except(:type, :message, :suggestion, :severity),
          explain_data: explain_data,
          backtrace: caller(1)
        )

        add_violation(violation)

        configuration.notifiers.each do |notifier|
          notifier.notify(violation)
        end
      end
    end

    def track
      reset_violations
      yield
      violations
    end

    def analyze(sql, model_class = nil)
      query_analyzer = QueryAnalyzer.new
      explain_analyzer = ExplainAnalyzer.new

      violations = query_analyzer.analyze(sql, model_class)
      explain_data = explain_analyzer.analyze_execution_plan(sql, ActiveRecord::Base.connection)

      {
        violations: violations,
        explain_data: explain_data,
        suggestions: violations.map { |v| v[:suggestion] }.compact
      }
    end
  end

  # Initialize violations array
  self.violations = []
end

# Auto-configure for Rails
if defined?(Rails)
  require_relative "sql_senpai/railtie"
end
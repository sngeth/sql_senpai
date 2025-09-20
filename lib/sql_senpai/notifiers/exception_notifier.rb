module SqlSenpai
  module Notifiers
    class ExceptionNotifier < BaseNotifier
      def notify(violation)
        raise SqlSenpai::ViolationError, build_error_message(violation)
      end

      private

      def build_error_message(violation)
        message = "Index violation detected!\n"
        message += "Type: #{violation.type}\n"
        message += "Severity: #{violation.severity}\n"
        message += "Message: #{violation.message}\n"
        message += "Suggestion: #{violation.suggestion}\n" if violation.suggestion

        # Use sanitized SQL or fingerprint for security
        if SqlSenpai.configuration.sanitize_sql_logs && SqlSenpai.configuration.show_sql_in_logs
          sanitized_sql = SqlSenpai::SqlSanitizer.sanitize_for_logging(violation.sql)
          message += "Query: #{sanitized_sql}\n"
        elsif SqlSenpai.configuration.show_sql_in_logs
          message += "Query: #{violation.sql}\n"
        else
          fingerprint = SqlSenpai::SqlSanitizer.generate_query_fingerprint(violation.sql)
          message += "Query ID: #{fingerprint}\n"
        end

        message += "Location: #{violation.location}"

        message
      end
    end
  end
end
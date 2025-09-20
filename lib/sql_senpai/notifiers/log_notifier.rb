module SqlSenpai
  module Notifiers
    class LogNotifier < BaseNotifier
      def notify(violation)
        logger = rails_logger || default_logger

        log_level = case violation.severity
                   when :high then :warn
                   when :medium then :info
                   when :low then :debug
                   else :info
                   end

        # Build message with configurable SQL logging
        message_parts = ["[SqlSenpai] #{violation.summary}"]

        if SqlSenpai.configuration.show_sql_in_logs
          sql_to_log = if SqlSenpai.configuration.sanitize_sql_logs
                        SqlSenpai::SqlSanitizer.sanitize_for_logging(violation.sql)
                      else
                        violation.sql
                      end
          message_parts << "Query: #{sql_to_log}"
        else
          # Show query fingerprint instead of full SQL
          fingerprint = SqlSenpai::SqlSanitizer.generate_query_fingerprint(violation.sql)
          message_parts << "Query ID: #{fingerprint}"
        end

        message_parts << "Location: #{violation.location}"
        message = message_parts.join(" | ")

        logger.send(log_level, message)
      end

      private

      def rails_logger
        Rails.logger if defined?(Rails)
      end

      def default_logger
        @default_logger ||= begin
          logger = Logger.new(STDOUT)
          logger.level = Logger::INFO
          logger
        end
      end
    end
  end
end
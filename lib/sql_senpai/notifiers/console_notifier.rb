module SqlSenpai
  module Notifiers
    class ConsoleNotifier < BaseNotifier
      def notify(violation)
        puts "\n#{colorize('🎌 SQL Senpai Notice:', :yellow)}"
        puts "  #{colorize('Type:', :cyan)} #{violation.type}"
        puts "  #{colorize('Severity:', :cyan)} #{colorize_severity(violation.severity)}"
        puts "  #{colorize('Message:', :cyan)} #{violation.message}"
        puts "  #{colorize('Suggestion:', :cyan)} #{violation.suggestion}" if violation.suggestion
        # Display SQL with security considerations
        if SqlSenpai.configuration.show_sql_in_logs
          sql_to_show = if SqlSenpai.configuration.sanitize_sql_logs
                         SqlSenpai::SqlSanitizer.sanitize_for_logging(violation.sql)
                       else
                         violation.sql
                       end
          puts "  #{colorize('Query:', :cyan)} #{truncate_sql(sql_to_show)}"
        else
          fingerprint = SqlSenpai::SqlSanitizer.generate_query_fingerprint(violation.sql)
          puts "  #{colorize('Query ID:', :cyan)} #{fingerprint}"
        end

        if violation.explain_data[:table_scan]
          puts "  #{colorize('⚠️  Table Scan Detected!', :red)} (#{violation.explain_data[:rows_examined]} rows examined)"
        end

        if violation.explain_data[:index_used]
          puts "  #{colorize('Index Used:', :cyan)} #{violation.explain_data[:index_used]}"
        end

        puts "  #{colorize('Location:', :cyan)} #{violation.location}"
        puts ""
      end

      private

      def colorize(text, color)
        return text unless supports_color?

        color_codes = {
          red: 31,
          green: 32,
          yellow: 33,
          blue: 34,
          magenta: 35,
          cyan: 36,
          white: 37
        }

        code = color_codes[color] || 37
        "\e[#{code}m#{text}\e[0m"
      end

      def colorize_severity(severity)
        case severity
        when :high
          colorize(severity.to_s.upcase, :red)
        when :medium
          colorize(severity.to_s.upcase, :yellow)
        when :low
          colorize(severity.to_s.upcase, :green)
        else
          severity.to_s.upcase
        end
      end

      def supports_color?
        STDOUT.tty? && ENV['NO_COLOR'].nil?
      end

      def truncate_sql(sql)
        return sql if sql.length <= 100
        "#{sql[0..97]}..."
      end
    end
  end
end
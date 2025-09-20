module SqlSenpai
  class Violation
    attr_reader :sql, :type, :message, :suggestion, :severity, :metadata, :explain_data, :backtrace, :timestamp

    def initialize(sql:, type:, message:, suggestion:, severity:, metadata: {}, explain_data: {}, backtrace: [])
      @sql = sql
      @type = type
      @message = message
      @suggestion = suggestion
      @severity = severity
      @metadata = metadata
      @explain_data = explain_data
      @backtrace = backtrace
      @timestamp = Time.current
    end

    def summary
      "[#{severity.to_s.upcase}] #{type}: #{message}"
    end

    def location
      return "Unknown location" if backtrace.empty?

      # Enhanced backtrace filtering for security
      filtered_trace = filter_sensitive_backtrace(backtrace)

      # Find the first application-level backtrace line
      app_trace = filtered_trace.find { |line| application_path?(line) }

      # If no app trace found, use the first filtered line
      location = app_trace || filtered_trace.first || "Unknown location"

      # Normalize path to relative from app root
      normalize_path(location)
    end

    def to_h
      {
        sql: sql,
        type: type,
        message: message,
        suggestion: suggestion,
        severity: severity,
        metadata: metadata,
        explain_data: explain_data,
        location: location,
        timestamp: timestamp
      }
    end

    def high_severity?
      severity == :high
    end

    def medium_severity?
      severity == :medium
    end

    def low_severity?
      severity == :low
    end

    private

    def filter_sensitive_backtrace(trace)
      trace.reject do |line|
        # Filter out gem paths, system paths, and internal Ruby paths
        line.include?('/gems/') ||
          line.include?('/ruby/') ||
          line.include?('/usr/') ||
          line.include?('/lib/ruby') ||
          line.include?('/opt/') ||
          line.include?('sql_senpai') ||
          line.include?('/System/') ||
          line.include?('/.rvm/') ||
          line.include?('/.rbenv/')
      end
    end

    def application_path?(line)
      # Check if this looks like an application path
      line.include?('/app/') ||
        line.include?('/config/') ||
        line.include?('/lib/') && !line.include?('/lib/ruby') ||
        line.match?(/\/[a-z_]+\/app\//) ||  # Rails app structure
        line.match?(/\/[a-z_]+\/(models|controllers|views|helpers)\//)
    end

    def normalize_path(path)
      return path unless path.is_a?(String)

      # Try to make path relative to common app roots
      if match = path.match(/(.*?\/(?:app|config|lib)\/.*?)(?:\s|$)/)
        relative_path = match[1]
        # Remove absolute path prefix if it looks like a full system path
        if relative_path.include?('/')
          parts = relative_path.split('/')
          # Find app-related directory and keep from there
          app_index = parts.find_index { |part| %w[app config lib].include?(part) }
          if app_index && app_index > 0
            return parts[app_index..-1].join('/')
          end
        end
        relative_path
      else
        # If we can't normalize it, just return the original but limit length
        path.length > 100 ? "#{path[0..97]}..." : path
      end
    end
  end
end
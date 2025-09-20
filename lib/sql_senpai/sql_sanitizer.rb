module SqlSenpai
  class SqlSanitizer
    # Common SQL value patterns to sanitize
    VALUE_PATTERNS = [
      # String literals (single and double quotes)
      /'[^']*'/,
      /"[^"]*"/,
      # Numbers (integers and floats)
      /\b\d+\.?\d*\b/,
      # Arrays/lists
      /\([^)]*\)/,
      # BETWEEN clauses
      /BETWEEN\s+[^A\s]+\s+AND\s+[^A\s]+/i
    ].freeze

    def self.sanitize_for_logging(sql)
      return nil if sql.nil?
      return '' if sql.strip.empty?

      sanitized = sql.dup

      # Replace string literals with placeholders
      sanitized = sanitized.gsub(/'[^']*'/, "'[REDACTED]'")
      sanitized = sanitized.gsub(/"[^"]*"/, '"[REDACTED]"')

      # Replace numeric values with placeholders
      sanitized = sanitized.gsub(/\b\d+\.?\d*\b/, '[NUMBER]')

      # Replace IN clauses with placeholders
      sanitized = sanitized.gsub(/IN\s*\([^)]+\)/i, 'IN ([REDACTED])')

      # Replace BETWEEN clauses (after string replacement to avoid double processing)
      sanitized = sanitized.gsub(/BETWEEN\s+\S+\s+AND\s+\S+/i, 'BETWEEN [REDACTED] AND [REDACTED]')

      # Normalize whitespace
      sanitized.gsub(/\s+/, ' ').strip
    end

    def self.generate_query_fingerprint(sql)
      return nil if sql.nil?

      # Create a fingerprint by removing all values and normalizing structure
      fingerprint = sql.dup

      # Remove all quoted strings and replace with placeholder
      fingerprint = fingerprint.gsub(/'[^']*'/, '?')
      fingerprint = fingerprint.gsub(/"[^"]*"/, '?')

      # Remove numbers
      fingerprint = fingerprint.gsub(/\b\d+\.?\d*\b/, '?')

      # Remove contents of parentheses
      fingerprint = fingerprint.gsub(/\([^)]*\)/, '(?)')

      # Normalize whitespace and case
      fingerprint = fingerprint.upcase.gsub(/\s+/, ' ').strip

      # Generate hash
      require 'digest'
      Digest::SHA256.hexdigest(fingerprint)[0..8]
    end
  end
end
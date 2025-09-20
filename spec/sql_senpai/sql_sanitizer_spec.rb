require 'spec_helper'

RSpec.describe SqlSenpai::SqlSanitizer do
  describe '.sanitize_for_logging' do
    it 'replaces string literals with placeholders' do
      sql = "SELECT * FROM users WHERE email = 'user@example.com'"
      result = described_class.sanitize_for_logging(sql)
      expect(result).to eq("SELECT * FROM users WHERE email = '[REDACTED]'")
    end

    it 'replaces double-quoted strings with placeholders' do
      sql = 'SELECT * FROM users WHERE name = "John Doe"'
      result = described_class.sanitize_for_logging(sql)
      expect(result).to eq('SELECT * FROM users WHERE name = "[REDACTED]"')
    end

    it 'replaces numeric values with placeholders' do
      sql = "SELECT * FROM users WHERE id = 123 AND age > 25"
      result = described_class.sanitize_for_logging(sql)
      expect(result).to eq("SELECT * FROM users WHERE id = [NUMBER] AND age > [NUMBER]")
    end

    it 'replaces IN clauses with placeholders' do
      sql = "SELECT * FROM users WHERE id IN (1, 2, 3, 4)"
      result = described_class.sanitize_for_logging(sql)
      expect(result).to eq("SELECT * FROM users WHERE id IN ([REDACTED])")
    end

    it 'replaces BETWEEN clauses with placeholders' do
      sql = "SELECT * FROM users WHERE created_at BETWEEN '2024-01-01' AND '2024-12-31'"
      result = described_class.sanitize_for_logging(sql)
      expect(result).to eq("SELECT * FROM users WHERE created_at BETWEEN [REDACTED] AND [REDACTED]")
    end

    it 'handles complex queries with multiple sensitive parts' do
      sql = "SELECT * FROM users WHERE email = 'admin@test.com' AND id IN (1,2,3) AND age BETWEEN 25 AND 65"
      result = described_class.sanitize_for_logging(sql)
      expected = "SELECT * FROM users WHERE email = '[REDACTED]' AND id IN ([REDACTED]) AND age BETWEEN [REDACTED] AND [REDACTED]"
      expect(result).to eq(expected)
    end

    it 'handles nil input' do
      expect(described_class.sanitize_for_logging(nil)).to be_nil
    end

    it 'handles empty input' do
      expect(described_class.sanitize_for_logging('')).to eq('')
      expect(described_class.sanitize_for_logging('   ')).to eq('')
    end

    it 'normalizes whitespace' do
      sql = "SELECT   *    FROM users   WHERE  id  =  123"
      result = described_class.sanitize_for_logging(sql)
      expect(result).to eq("SELECT * FROM users WHERE id = [NUMBER]")
    end
  end

  describe '.generate_query_fingerprint' do
    it 'generates consistent fingerprints for similar queries' do
      sql1 = "SELECT * FROM users WHERE id = 123"
      sql2 = "SELECT * FROM users WHERE id = 456"
      fingerprint1 = described_class.generate_query_fingerprint(sql1)
      fingerprint2 = described_class.generate_query_fingerprint(sql2)

      expect(fingerprint1).to eq(fingerprint2)
      expect(fingerprint1).to match(/^[a-f0-9]{9}$/)
    end

    it 'generates different fingerprints for different query structures' do
      sql1 = "SELECT * FROM users WHERE id = 123"
      sql2 = "SELECT name FROM users WHERE email = 'test@example.com'"
      fingerprint1 = described_class.generate_query_fingerprint(sql1)
      fingerprint2 = described_class.generate_query_fingerprint(sql2)

      expect(fingerprint1).not_to eq(fingerprint2)
    end

    it 'handles nil input' do
      expect(described_class.generate_query_fingerprint(nil)).to be_nil
    end

    it 'removes all sensitive data for fingerprinting' do
      sql = "SELECT * FROM users WHERE email = 'secret@test.com' AND password = 'secret123'"
      fingerprint = described_class.generate_query_fingerprint(sql)

      # Fingerprint should be deterministic and not contain sensitive data
      expect(fingerprint).to be_a(String)
      expect(fingerprint.length).to eq(9)
      expect(fingerprint).to match(/^[a-f0-9]+$/)
    end
  end
end
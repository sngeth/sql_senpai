require 'spec_helper'

RSpec.describe SqlSenpai::Violation do
  let(:violation) do
    described_class.new(
      sql: "SELECT * FROM users WHERE email = 'test@example.com'",
      type: :leftmost_prefix_violation,
      message: "Query doesn't use leftmost column",
      suggestion: "Add leftmost column to WHERE clause",
      severity: :high,
      metadata: { index_name: 'index_users_on_email_and_created_at' },
      explain_data: { table_scan: true, rows_examined: 1000 },
      backtrace: ["app/models/user.rb:10:in `find_by_email'", "sql_senpai/violation.rb:5"]
    )
  end

  describe '#summary' do
    it 'returns formatted summary with severity and type' do
      expect(violation.summary).to eq("[HIGH] leftmost_prefix_violation: Query doesn't use leftmost column")
    end
  end

  describe '#location' do
    it 'returns first non-gem backtrace line' do
      expect(violation.location).to eq("app/models/user.rb:10:in `find_by_email'")
    end

    context 'when backtrace is empty' do
      let(:violation) do
        described_class.new(
          sql: "SELECT * FROM users",
          type: :test,
          message: "Test",
          suggestion: "Test",
          severity: :low,
          backtrace: []
        )
      end

      it 'returns unknown location' do
        expect(violation.location).to eq("Unknown location")
      end
    end
  end

  describe '#to_h' do
    it 'returns hash representation' do
      hash = violation.to_h
      expect(hash[:sql]).to eq("SELECT * FROM users WHERE email = 'test@example.com'")
      expect(hash[:type]).to eq(:leftmost_prefix_violation)
      expect(hash[:severity]).to eq(:high)
      expect(hash[:metadata]).to eq({ index_name: 'index_users_on_email_and_created_at' })
      expect(hash[:timestamp]).to be_a(Time)
    end
  end

  describe 'severity helpers' do
    context 'high severity' do
      it 'returns true for high_severity?' do
        expect(violation.high_severity?).to be true
        expect(violation.medium_severity?).to be false
        expect(violation.low_severity?).to be false
      end
    end

    context 'medium severity' do
      let(:violation) do
        described_class.new(
          sql: "SELECT * FROM users",
          type: :test,
          message: "Test",
          suggestion: "Test",
          severity: :medium
        )
      end

      it 'returns true for medium_severity?' do
        expect(violation.high_severity?).to be false
        expect(violation.medium_severity?).to be true
        expect(violation.low_severity?).to be false
      end
    end
  end
end
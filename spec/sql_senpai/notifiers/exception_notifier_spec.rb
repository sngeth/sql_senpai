require 'spec_helper'

RSpec.describe SqlSenpai::Notifiers::ExceptionNotifier do
  let(:notifier) { described_class.new }
  let(:violation) do
    SqlSenpai::Violation.new(
      sql: "SELECT * FROM users",
      type: :leftmost_prefix_violation,
      message: "Query doesn't use leftmost column",
      suggestion: "Add leftmost column",
      severity: :high,
      backtrace: ["app/models/user.rb:10"]
    )
  end

  describe '#notify' do
    it 'raises SqlSenpai::ViolationError' do
      expect { notifier.notify(violation) }.to raise_error(SqlSenpai::ViolationError)
    end

    it 'includes violation details in error message' do
      expect { notifier.notify(violation) }.to raise_error do |error|
        expect(error.message).to include("leftmost_prefix_violation")
        expect(error.message).to include("high")  # Severity is lowercase in the error message
        expect(error.message).to include("Query doesn't use leftmost column")
        expect(error.message).to include("Add leftmost column")
        expect(error.message).to include("SELECT * FROM users")
        expect(error.message).to include("app/models/user.rb:10")
      end
    end

    context 'without suggestion' do
      let(:violation) do
        SqlSenpai::Violation.new(
          sql: "SELECT * FROM users",
          type: :test,
          message: "Test message",
          suggestion: nil,
          severity: :low,
          backtrace: []
        )
      end

      it 'builds error message without suggestion line' do
        expect { notifier.notify(violation) }.to raise_error do |error|
          expect(error.message).to include("Test message")
          expect(error.message).not_to include("Suggestion: \n")
        end
      end
    end
  end
end
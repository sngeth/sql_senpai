require 'spec_helper'

RSpec.describe SqlSenpai::Notifiers::ConsoleNotifier do
  let(:notifier) { described_class.new }
  let(:violation) do
    SqlSenpai::Violation.new(
      sql: "SELECT * FROM users WHERE email = 'test@example.com'",
      type: :leftmost_prefix_violation,
      message: "Query doesn't use leftmost column",
      suggestion: "Add leftmost column to WHERE clause",
      severity: :high,
      metadata: { index_name: 'index_users_on_email' },
      explain_data: { table_scan: true, rows_examined: 1000, index_used: nil },
      backtrace: ["app/models/user.rb:10"]
    )
  end

  describe '#notify' do
    it 'outputs violation information to console' do
      expect { notifier.notify(violation) }.to output(/SQL Senpai Notice/).to_stdout
    end

    it 'displays violation type' do
      expect { notifier.notify(violation) }.to output(/leftmost_prefix_violation/).to_stdout
    end

    it 'displays severity' do
      expect { notifier.notify(violation) }.to output(/HIGH/).to_stdout
    end

    it 'displays message' do
      expect { notifier.notify(violation) }.to output(/Query doesn't use leftmost column/).to_stdout
    end

    it 'displays suggestion' do
      expect { notifier.notify(violation) }.to output(/Add leftmost column to WHERE clause/).to_stdout
    end

    it 'displays location' do
      expect { notifier.notify(violation) }.to output(/app\/models\/user\.rb:10/).to_stdout
    end

    context 'with table scan detected' do
      it 'warns about table scan' do
        expect { notifier.notify(violation) }.to output(/Table Scan Detected/).to_stdout
        expect { notifier.notify(violation) }.to output(/1000 rows examined/).to_stdout
      end
    end

    context 'with index used' do
      let(:violation) do
        SqlSenpai::Violation.new(
          sql: "SELECT * FROM users",
          type: :test,
          message: "Test",
          suggestion: "Test",
          severity: :low,
          explain_data: { index_used: 'index_users_on_email' }
        )
      end

      it 'displays index used' do
        expect { notifier.notify(violation) }.to output(/index_users_on_email/).to_stdout
      end
    end

    context 'with long SQL query' do
      let(:violation) do
        SqlSenpai::Violation.new(
          sql: "SELECT " + "* " * 100 + "FROM users",
          type: :test,
          message: "Test",
          suggestion: "Test",
          severity: :low
        )
      end

      it 'truncates SQL to 100 characters' do
        output = capture_stdout { notifier.notify(violation) }
        expect(output).to include("...")
        expect(output.scan(/SELECT/).count).to eq(1)
      end
    end
  end

  def capture_stdout(&block)
    original_stdout = $stdout
    $stdout = StringIO.new
    block.call
    $stdout.string
  ensure
    $stdout = original_stdout
  end
end
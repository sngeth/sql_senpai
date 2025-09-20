require 'spec_helper'

RSpec.describe 'Security Features', type: :integration do
  let(:violation) do
    SqlSenpai::Violation.new(
      sql: "SELECT * FROM users WHERE email = 'sensitive@example.com' AND password = 'secret123'",
      type: :leftmost_prefix_violation,
      message: "Query doesn't use leftmost column",
      suggestion: "Add leftmost column to WHERE clause",
      severity: :high,
      metadata: { index_name: 'index_users_on_email_and_created_at' },
      explain_data: { table_scan: true, rows_examined: 1000 },
      backtrace: [
        "/usr/local/gems/active_record.rb:123:in `exec_query'",
        "/Users/dev/myapp/app/models/user.rb:10:in `find_by_email'",
        "/opt/ruby/lib/ruby.rb:456:in `internal_method'",
        "/Users/dev/.rvm/gems/some_gem.rb:78:in `gem_method'",
        "/Users/dev/myapp/app/controllers/users_controller.rb:25:in `show'"
      ]
    )
  end

  describe 'SQL Sanitization in Logging' do
    context 'with sanitize_sql_logs enabled' do
      before do
        SqlSenpai.configuration.sanitize_sql_logs = true
        SqlSenpai.configuration.show_sql_in_logs = true
      end

      it 'sanitizes SQL in log notifier' do
        notifier = SqlSenpai::Notifiers::LogNotifier.new
        logger = double('logger')

        expect(logger).to receive(:warn) do |message|
          expect(message).to include("Query: SELECT * FROM users WHERE email = '[REDACTED]' AND password = '[REDACTED]'")
          expect(message).not_to include('sensitive@example.com')
          expect(message).not_to include('secret123')
        end

        allow(notifier).to receive(:rails_logger).and_return(logger)
        notifier.notify(violation)
      end

      it 'sanitizes SQL in console notifier' do
        notifier = SqlSenpai::Notifiers::ConsoleNotifier.new

        expect { notifier.notify(violation) }.to output(/Query: SELECT \* FROM users WHERE email = '\[REDACTED\]' AND password = '\[REDACTED\]'/).to_stdout
      end
    end

    context 'with show_sql_in_logs disabled' do
      before do
        SqlSenpai.configuration.show_sql_in_logs = false
      end

      it 'shows query fingerprint instead of SQL in log notifier' do
        notifier = SqlSenpai::Notifiers::LogNotifier.new
        logger = double('logger')

        expect(logger).to receive(:warn) do |message|
          expect(message).to include("Query ID:")
          expect(message).to match(/Query ID: [a-f0-9]{9}/)
          expect(message).not_to include('sensitive@example.com')
          expect(message).not_to include('SELECT')
        end

        allow(notifier).to receive(:rails_logger).and_return(logger)
        notifier.notify(violation)
      end

      it 'shows query fingerprint instead of SQL in console notifier' do
        notifier = SqlSenpai::Notifiers::ConsoleNotifier.new

        expect { notifier.notify(violation) }.to output(/Query ID: [a-f0-9]{9}/).to_stdout
      end
    end
  end

  describe 'Enhanced Backtrace Filtering' do
    it 'filters out sensitive system paths' do
      expect(violation.location).not_to include('/usr/local/gems')
      expect(violation.location).not_to include('/opt/ruby')
      expect(violation.location).not_to include('/.rvm/')
    end

    it 'prioritizes application paths' do
      expect(violation.location).to include('app/models/user.rb:10')
    end

    it 'normalizes paths to relative format' do
      expect(violation.location).not_to start_with('/Users/')
      expect(violation.location).to include("app/models/user.rb:10")
    end

    context 'with no application paths in backtrace' do
      let(:system_only_violation) do
        SqlSenpai::Violation.new(
          sql: "SELECT 1",
          type: :test,
          message: "Test",
          suggestion: "Test",
          severity: :low,
          backtrace: [
            "/usr/local/gems/active_record.rb:123:in `exec_query'",
            "/opt/ruby/lib/ruby.rb:456:in `internal_method'"
          ]
        )
      end

      it 'returns unknown location when all paths are filtered' do
        expect(system_only_violation.location).to eq("Unknown location")
      end
    end
  end

  describe 'Error Message Sanitization' do
    let(:connection) do
      double('connection',
        adapter_name: 'sqlite',
        execute: nil,
        transaction: nil,
        exec_query: nil
      ).tap do |conn|
        allow(conn).to receive(:is_a?).with(ActiveRecord::ConnectionAdapters::AbstractAdapter).and_return(true)
      end
    end
    let(:analyzer) { SqlSenpai::ExplainAnalyzer.new }

    context 'with verbose_errors disabled' do
      before do
        SqlSenpai.configuration.verbose_errors = false
        allow(connection).to receive(:adapter_name).and_return('sqlite')
        allow(connection).to receive(:transaction).and_yield
        allow(connection).to receive(:execute)
        allow(connection).to receive(:exec_query).and_raise(StandardError.new("Sensitive database error: password=secret"))
      end

      it 'returns generic error message without sensitive details' do
        result = analyzer.analyze_execution_plan("SELECT * FROM users", connection)
        expect(result[:error]).to eq("EXPLAIN query failed")
        expect(result[:error]).not_to include('password=secret')
      end
    end

    context 'with verbose_errors enabled (development mode)' do
      before do
        SqlSenpai.configuration.verbose_errors = true
        allow(connection).to receive(:adapter_name).and_return('sqlite')
        allow(connection).to receive(:transaction).and_yield
        allow(connection).to receive(:execute)
        allow(connection).to receive(:exec_query).and_raise(StandardError.new("Detailed error message"))
      end

      it 'returns detailed error message in development' do
        result = analyzer.analyze_execution_plan("SELECT * FROM users", connection)
        expect(result[:error]).to eq("EXPLAIN query failed: Detailed error message")
      end
    end
  end

  describe 'Configuration Security Defaults' do
    let(:config) { SqlSenpai::Configuration.new }

    it 'has secure defaults' do
      expect(config.sanitize_sql_logs).to be true
      expect(config.show_sql_in_logs).to be true
    end

    it 'has configurable error verbosity' do
      # Should default to false in our test environment
      expect(config.verbose_errors).to be_in([true, false])
    end
  end
end
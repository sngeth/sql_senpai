require 'spec_helper'

RSpec.describe SqlSenpai::ExplainAnalyzer do
  let(:analyzer) { described_class.new }
  let(:connection) { ActiveRecord::Base.connection }

  describe '#analyze_execution_plan' do
    context 'with SQLite adapter' do
      it 'parses SQLite EXPLAIN output' do
        sql = "SELECT * FROM users WHERE email = 'test@example.com'"
        result = analyzer.analyze_execution_plan(sql, connection)

        expect(result[:adapter]).to eq('sqlite')
        expect(result).to have_key(:uses_index)
        expect(result).to have_key(:table_scan)
        expect(result).to have_key(:operations)
      end

      it 'detects table scans' do
        sql = "SELECT * FROM users WHERE name = 'John'"
        result = analyzer.analyze_execution_plan(sql, connection)

        expect(result[:table_scan]).to be true
      end

      it 'detects index usage' do
        sql = "SELECT * FROM users WHERE email = 'test@example.com'"
        result = analyzer.analyze_execution_plan(sql, connection)

        expect(result[:uses_index]).to be true
      end
    end

    context 'with invalid SQL' do
      it 'returns error information' do
        sql = "INVALID SQL QUERY"
        result = analyzer.analyze_execution_plan(sql, connection)

        expect(result).to have_key(:error)
        expect(result[:error]).to be_a(String)
      end
    end

    context 'with nil inputs' do
      it 'returns empty hash for nil SQL' do
        result = analyzer.analyze_execution_plan(nil, connection)
        expect(result).to eq({})
      end

      it 'returns empty hash for nil connection' do
        sql = "SELECT * FROM users"
        result = analyzer.analyze_execution_plan(sql, nil)
        expect(result).to eq({})
      end
    end

    context 'adapter detection' do
      it 'handles different adapter names correctly' do
        # Test MySQL pattern matching
        mock_result = double('result',
          rows: [['1', '1', 'SIMPLE', 'table1', 'ALL', nil, nil, nil, '1', '100.00', nil]],
          first: {
            'type' => 'ALL',
            'key' => nil,
            'possible_keys' => nil,
            'rows' => 1,
            'Extra' => nil,
            'select_type' => 'SIMPLE'
          }
        )
        allow(connection).to receive(:adapter_name).and_return('Mysql2')
        allow(connection).to receive(:exec_query).and_return(mock_result)

        result = analyzer.analyze_execution_plan("SELECT 1", connection)
        expect(result[:adapter]).to eq('mysql')
      end

      it 'falls back to generic parsing for unknown adapters' do
        mock_result = double('result', to_a: [])
        allow(connection).to receive(:adapter_name).and_return('UnknownAdapter')
        allow(connection).to receive(:transaction) do |&block|
          begin
            block.call
          rescue ActiveRecord::Rollback
            # Expected rollback, ignore
          end
        end
        allow(connection).to receive(:execute)
        allow(connection).to receive(:exec_query).and_return(mock_result)
        allow(analyzer).to receive(:production_environment?).and_return(false)

        result = analyzer.analyze_execution_plan("SELECT 1", connection)
        expect(result[:adapter]).to eq('unknown')
        expect(result).to have_key(:raw_result)
      end
    end

    context 'with SQL injection attempts' do
      it 'blocks malicious DROP statements' do
        result = analyzer.analyze_execution_plan("SELECT * FROM users; DROP TABLE users;", connection)
        expect(result[:error]).to eq("Multiple statements not allowed")
      end

      it 'blocks INSERT statements' do
        result = analyzer.analyze_execution_plan("INSERT INTO users (name) VALUES ('hacker')", connection)
        expect(result[:error]).to eq("Only SELECT statements allowed")
      end

      it 'blocks UNION-based injection' do
        result = analyzer.analyze_execution_plan("SELECT * FROM users UNION SELECT * FROM passwords", connection)
        expect(result[:error]).to eq("SET operations (UNION/EXCEPT/INTERSECT) not allowed")
      end

      it 'allows legitimate SELECT queries' do
        allow(connection).to receive(:adapter_name).and_return('sqlite')
        allow(connection).to receive(:transaction) do |&block|
          begin
            block.call
          rescue ActiveRecord::Rollback
            # Expected rollback, ignore
          end
        end
        allow(connection).to receive(:execute)
        allow(connection).to receive(:exec_query).and_return(double('result', rows: []))

        result = analyzer.analyze_execution_plan("SELECT * FROM users WHERE id = 1", connection)
        expect(result).not_to have_key(:error)
      end
    end

    context 'with EXPLAIN analysis completely disabled' do
      before do
        SqlSenpai.configuration.enable_explain_analysis = false
      end

      after do
        SqlSenpai.configuration.enable_explain_analysis = true
      end

      it 'skips all EXPLAIN analysis when disabled' do
        sql = "SELECT * FROM users WHERE id = 1"
        result = analyzer.analyze_execution_plan(sql, connection)

        expect(result[:skipped]).to be true
        expect(result[:reason]).to eq("EXPLAIN analysis disabled by configuration")
        expect(result[:static_analysis_only]).to be true
      end
    end
  end
end
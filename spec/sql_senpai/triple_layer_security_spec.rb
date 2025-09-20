require 'spec_helper'

RSpec.describe 'Triple-Layer SQL Injection Protection', type: :integration do
  let(:analyzer) { SqlSenpai::ExplainAnalyzer.new }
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

  before do
    allow(connection).to receive(:adapter_name).and_return('sqlite')
  end

  describe 'LAYER 1: SQL Parser Validation' do
    context 'with multiple statements' do
      it 'blocks semicolon-separated statements' do
        malicious_sql = "SELECT * FROM users; DROP TABLE users;"
        result = analyzer.analyze_execution_plan(malicious_sql, connection)
        expect(result[:valid]).to be false
        expect(result[:error]).to include("Multiple statements not allowed")
      end
    end

    context 'with SQL comments' do
      it 'blocks line comments' do
        malicious_sql = "SELECT * FROM users -- DROP TABLE users"
        result = analyzer.analyze_execution_plan(malicious_sql, connection)
        expect(result[:valid]).to be false
        expect(result[:error]).to include("SQL comments not allowed")
      end

      it 'blocks block comments' do
        malicious_sql = "SELECT * FROM users /*DROP TABLE users*/"
        result = analyzer.analyze_execution_plan(malicious_sql, connection)
        expect(result[:valid]).to be false
        expect(result[:error]).to include("SQL comments not allowed")
      end
    end

    context 'with UNION-based injection' do
      it 'blocks UNION SELECT attacks' do
        malicious_sql = "SELECT id FROM users UNION SELECT password FROM admin"
        result = analyzer.analyze_execution_plan(malicious_sql, connection)
        expect(result[:valid]).to be false
        expect(result[:error]).to include("SET operations (UNION/EXCEPT/INTERSECT) not allowed")
      end

      it 'blocks UNION ALL SELECT attacks' do
        malicious_sql = "SELECT id FROM users UNION ALL SELECT password FROM admin"
        result = analyzer.analyze_execution_plan(malicious_sql, connection)
        expect(result[:valid]).to be false
        expect(result[:error]).to include("SET operations (UNION/EXCEPT/INTERSECT) not allowed")
      end
    end

    context 'with DDL/DML injection' do
      it 'blocks DROP statements' do
        malicious_sql = "SELECT * FROM users WHERE id = 1; DROP TABLE users"
        result = analyzer.analyze_execution_plan(malicious_sql, connection)
        expect(result[:valid]).to be false
        expect(result[:error]).to include("Multiple statements not allowed")
      end

      it 'blocks INSERT statements' do
        malicious_sql = "SELECT 1; INSERT INTO users (admin) VALUES (true)"
        result = analyzer.analyze_execution_plan(malicious_sql, connection)
        expect(result[:valid]).to be false
        expect(result[:error]).to include("Multiple statements not allowed")
      end
    end

    context 'with system function attacks' do
      it 'blocks time-based attacks' do
        malicious_sql = "SELECT SLEEP(10)"

        result = analyzer.analyze_execution_plan(malicious_sql, connection)
        expect(result[:valid]).to be false
        expect(result[:error]).to eq("Dangerous function calls detected")
      end

      it 'blocks file operations' do
        malicious_sql = "SELECT LOAD_FILE('/etc/passwd')"

        result = analyzer.analyze_execution_plan(malicious_sql, connection)
        expect(result[:valid]).to be false
        expect(result[:error]).to eq("Dangerous function calls detected")
      end

      it 'blocks system command execution' do
        malicious_sql = "SELECT * FROM users; EXEC xp_cmdshell('rm -rf /')"
        result = analyzer.analyze_execution_plan(malicious_sql, connection)
        expect(result[:valid]).to be false
        expect(result[:error]).to include("Invalid SQL syntax")
      end
    end

    context 'with information schema attacks' do
      it 'blocks information_schema access' do
        malicious_sql = "SELECT table_name FROM INFORMATION_SCHEMA.tables"
        result = analyzer.analyze_execution_plan(malicious_sql, connection)
        expect(result[:valid]).to be false
        expect(result[:error]).to include("System table access not allowed")
      end

      it 'blocks system database access' do
        malicious_sql = "SELECT * FROM mysql.user"
        result = analyzer.analyze_execution_plan(malicious_sql, connection)
        expect(result[:valid]).to be false
        expect(result[:error]).to include("System table access not allowed")
      end
    end

    context 'with complexity attacks' do
      it 'blocks deeply nested subqueries' do
        nested_sql = "SELECT * FROM users WHERE id IN (SELECT id FROM posts WHERE user_id IN (SELECT id FROM accounts WHERE id IN (SELECT id FROM profiles WHERE id IN (SELECT id FROM settings WHERE id IN (SELECT id FROM data)))))"
        result = analyzer.analyze_execution_plan(nested_sql, connection)
        expect(result[:valid]).to be false
        expect(result[:error]).to include("Query too complex")
      end
    end

    context 'with legitimate queries' do
      it 'allows simple SELECT statements' do
        safe_sql = "SELECT * FROM users WHERE id = 1"

        # Mock the subsequent layers
        allow(analyzer).to receive(:execute_explain_safely).and_return({ adapter: 'sqlite' })

        result = analyzer.analyze_execution_plan(safe_sql, connection)
        expect(result).not_to have_key(:error)
        expect(result).not_to have_key(:valid)
      end

      it 'allows SELECT with string literals containing dangerous words' do
        safe_sql = "SELECT * FROM users WHERE name = 'DROP TABLE test'"

        allow(analyzer).to receive(:execute_explain_safely).and_return({ adapter: 'sqlite' })

        result = analyzer.analyze_execution_plan(safe_sql, connection)
        expect(result).not_to have_key(:error)
      end
    end
  end

  describe 'LAYER 2: Read-Only Transaction Sandbox' do
    before do
      # Allow past Layer 1 validation
      allow(analyzer).to receive(:validate_sql_structure).and_return({ valid: true })
      allow(analyzer).to receive(:production_environment?).and_return(false)
    end

    it 'executes EXPLAIN in read-only transaction' do
      safe_sql = "SELECT * FROM users"
      allow(connection).to receive(:adapter_name).and_return('postgresql')

      expect(connection).to receive(:transaction) do |&block|
        begin
          block.call
        rescue ActiveRecord::Rollback
          # Expected rollback, ignore
        end
      end
      expect(connection).to receive(:execute).with("SET TRANSACTION READ ONLY")
      expect(connection).to receive(:execute).with("SET statement_timeout = '5s'")
      expect(connection).to receive(:exec_query).and_return(double('result', rows: []))

      analyzer.analyze_execution_plan(safe_sql, connection)
    end

    it 'sets statement timeout' do
      safe_sql = "SELECT * FROM users"
      allow(connection).to receive(:adapter_name).and_return('postgresql')

      expect(connection).to receive(:transaction) do |&block|
        begin
          block.call
        rescue ActiveRecord::Rollback
          # Expected rollback, ignore
        end
      end
      expect(connection).to receive(:execute).with("SET TRANSACTION READ ONLY")
      expect(connection).to receive(:execute).with("SET statement_timeout = '5s'")
      expect(connection).to receive(:exec_query).and_return(double('result', rows: []))

      analyzer.analyze_execution_plan(safe_sql, connection)
    end

    it 'handles execution errors gracefully' do
      safe_sql = "SELECT * FROM users"

      allow(connection).to receive(:transaction).and_raise(StandardError.new("Connection failed"))

      result = analyzer.analyze_execution_plan(safe_sql, connection)
      expect(result[:error]).to eq("EXPLAIN query failed")
    end

    it 'skips read-only for SQLite' do
      safe_sql = "SELECT * FROM users"
      allow(connection).to receive(:adapter_name).and_return('sqlite3')

      expect(connection).to receive(:transaction) do |&block|
        begin
          block.call
        rescue ActiveRecord::Rollback
          # Expected rollback, ignore
        end
      end
      expect(connection).not_to receive(:execute).with("SET TRANSACTION READ ONLY")
      expect(connection).to receive(:exec_query).and_return(double('result', rows: []))

      analyzer.analyze_execution_plan(safe_sql, connection)
    end
  end

  describe 'LAYER 3: Environment-Based Restrictions' do
    before do
      SqlSenpai.configuration.allow_explain_in_production = false
    end

    it 'blocks EXPLAIN in production environment' do
      safe_sql = "SELECT * FROM users"

      allow(analyzer).to receive(:production_environment?).and_return(true)

      result = analyzer.analyze_execution_plan(safe_sql, connection)
      expect(result[:skipped]).to be true
      expect(result[:reason]).to include("EXPLAIN disabled in production for security")
      expect(result[:static_analysis_only]).to be true
    end

    it 'allows EXPLAIN in development environment' do
      safe_sql = "SELECT * FROM users"

      allow(analyzer).to receive(:production_environment?).and_return(false)
      allow(analyzer).to receive(:execute_explain_safely).and_return({ adapter: 'sqlite' })

      result = analyzer.analyze_execution_plan(safe_sql, connection)
      expect(result).not_to have_key(:skipped)
    end

    it 'allows EXPLAIN in production when explicitly configured' do
      SqlSenpai.configuration.allow_explain_in_production = true
      safe_sql = "SELECT * FROM users"

      allow(analyzer).to receive(:production_environment?).and_return(true)
      allow(analyzer).to receive(:execute_explain_safely).and_return({ adapter: 'sqlite' })

      result = analyzer.analyze_execution_plan(safe_sql, connection)
      expect(result).not_to have_key(:skipped)
    end
  end

  describe 'Integration: All Layers Working Together' do
    it 'provides layered protection against sophisticated attacks' do
      # Even if an attacker somehow bypasses one layer, others catch it
      sophisticated_attack = "SELECT/**/id/**/FROM/**/users/**/UNION/**/SELECT/**/password/**/FROM/**/admin"

      result = analyzer.analyze_execution_plan(sophisticated_attack, connection)

      # Should be caught by Layer 1 (SQL parser validation)
      expect(result[:valid]).to be false
      expect(result[:error]).to include("SQL comments not allowed")
    end

    it 'allows legitimate queries through all layers in development' do
      safe_sql = "SELECT id, name FROM users WHERE created_at > '2024-01-01' ORDER BY name LIMIT 10"

      allow(analyzer).to receive(:production_environment?).and_return(false)
      allow(connection).to receive(:transaction).and_yield
      allow(connection).to receive(:execute)
      allow(connection).to receive(:exec_query).and_return(double('result', rows: []))
      allow(analyzer).to receive(:parse_explain_result).and_return({ adapter: 'sqlite' })

      result = analyzer.analyze_execution_plan(safe_sql, connection)

      expect(result).not_to have_key(:error)
      expect(result).not_to have_key(:skipped)
      expect(result[:adapter]).to eq('sqlite')
    end
  end
end
require 'spec_helper'

RSpec.describe SqlSenpai::QueryAnalyzer do
  let(:analyzer) { described_class.new }

  describe '#analyze' do
    context 'with leftmost prefix violations' do
      it 'detects missing leftmost column in composite index' do
        # Posts has index on [:user_id, :created_at, :status]
        sql = "SELECT * FROM posts WHERE created_at > '2024-01-01' AND status = 'published'"
        violations = analyzer.analyze(sql, Post)

        expect(violations).to include(
          hash_including(
            type: :leftmost_prefix_violation,
            severity: :high,
            missing_leftmost: 'user_id'
          )
        )
      end

      it 'does not report violation when leftmost column is used' do
        sql = "SELECT * FROM posts WHERE user_id = 1 AND status = 'published'"
        violations = analyzer.analyze(sql, Post)

        leftmost_violations = violations.select { |v| v[:type] == :leftmost_prefix_violation }
        expect(leftmost_violations).to be_empty
      end
    end

    context 'with column skipping violations' do
      it 'detects skipped intermediate columns' do
        # Posts has index on [:user_id, :created_at, :status]
        sql = "SELECT * FROM posts WHERE user_id = 1 AND status = 'published'"
        violations = analyzer.analyze(sql, Post)

        expect(violations).to include(
          hash_including(
            type: :column_skip_violation,
            severity: :medium,
            skipped_columns: ['created_at']
          )
        )
      end

      it 'does not report violation when columns are used in order' do
        sql = "SELECT * FROM posts WHERE user_id = 1 AND created_at > '2024-01-01'"
        violations = analyzer.analyze(sql, Post)

        skip_violations = violations.select { |v| v[:type] == :column_skip_violation }
        expect(skip_violations).to be_empty
      end
    end

    context 'with function wrapping violations' do
      it 'detects functions applied to indexed columns' do
        sql = "SELECT * FROM users WHERE YEAR(created_at) = 2024"
        violations = analyzer.analyze(sql, User)

        expect(violations).to include(
          hash_including(
            type: :function_wrapped_column,
            severity: :high,
            column: 'created_at',
            function: 'YEAR'
          )
        )
      end

      it 'suggests alternatives for common functions' do
        sql = "SELECT * FROM users WHERE DATE(created_at) = '2024-01-01'"
        violations = analyzer.analyze(sql, User)

        function_violation = violations.find { |v| v[:type] == :function_wrapped_column }
        expect(function_violation[:suggestion]).to include('range conditions')
      end
    end

    context 'with range condition placement' do
      it 'detects inefficient range condition placement' do
        # Users has index on [:status, :age, :created_at]
        sql = "SELECT * FROM users WHERE status = 'active' AND age > 18 AND created_at = '2024-01-01'"
        violations = analyzer.analyze(sql, User)

        expect(violations).to include(
          hash_including(
            type: :inefficient_range_placement,
            severity: :medium,
            range_column: 'age'
          )
        )
      end
    end

    context 'with configuration' do
      before do
        SqlSenpai.configuration.exclude_small_tables = true
        SqlSenpai.configuration.small_table_threshold = 100
      end

      it 'skips analysis for small tables when configured' do
        allow(Post).to receive(:count).and_return(50)
        sql = "SELECT * FROM posts WHERE status = 'published'"
        violations = analyzer.analyze(sql, Post)

        expect(violations).to be_empty
      end

      it 'analyzes large tables' do
        allow(Post).to receive(:count).and_return(1000)
        sql = "SELECT * FROM posts WHERE status = 'published'"
        violations = analyzer.analyze(sql, Post)

        expect(violations).not_to be_empty
      end
    end

    context 'with ignored patterns' do
      before do
        SqlSenpai.configuration.ignored_patterns = [/SELECT 1/i, /schema_migrations/]
      end

      it 'skips queries matching ignored patterns' do
        sql = "SELECT 1"
        violations = analyzer.analyze(sql, User)

        expect(violations).to be_empty
      end

      it 'analyzes queries not matching ignored patterns' do
        sql = "SELECT * FROM users WHERE email = 'test@example.com'"
        violations = analyzer.analyze(sql, User)

        expect(violations).not_to be_empty
      end
    end
  end
end
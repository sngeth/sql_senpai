# SQL Senpai 🎌

Your wise SQL mentor! A Rails gem that detects inefficient database queries caused by poor composite index usage. SQL Senpai helps you identify when your queries aren't taking full advantage of your database indexes, potentially leading to slow queries and full table scans. Notice me, SQL-senpai!

## Features

### Query Performance Analysis
- **Leftmost Prefix Violations**: Detects when queries skip the leftmost column of a composite index
- **Column Skipping**: Identifies when queries skip intermediate columns in composite indexes
- **Function-Wrapped Columns**: Catches when functions prevent index usage
- **Range Condition Analysis**: Warns about suboptimal range condition placement
- **EXPLAIN Plan Analysis**: Real-time query execution plan analysis

### Triple-Layer SQL Injection Protection 🛡️
- **Layer 1 - SQL Parser Validation**: Uses real SQL parsing with `pg_query` gem to validate query structure
- **Layer 2 - Read-Only Transaction Sandbox**: Executes EXPLAIN queries in isolated, read-only transactions
- **Layer 3 - Environment-Based Restrictions**: Configurable production safety controls

### Security Features
- **Real SQL Parsing**: AST-based validation prevents bypass attempts
- **Multiple Statement Blocking**: Prevents compound SQL injection attacks
- **System Table Protection**: Blocks access to information_schema and system databases
- **Dangerous Function Detection**: Identifies and blocks risky SQL functions
- **Query Complexity Limits**: Prevents resource exhaustion attacks
- **SQL Comment Filtering**: Removes potential injection vectors

### Monitoring & Integration
- **Multiple Notification Channels**: Console, log, and exception notifications
- **Configurable Thresholds**: Customize when to trigger warnings
- **Test Environment Integration**: Helps catch issues during testing
- **Production Safety**: Secure defaults for production environments

## Installation

Add this line to your application's Gemfile:

```ruby
gem 'sql_senpai'
```

And then execute:

```bash
bundle install
```

Or install it yourself as:

```bash
gem install sql_senpai
```

## Configuration

Create an initializer `config/initializers/sql_senpai.rb`:

```ruby
SqlSenpai.configure do |config|
  # Enable in development and test environments
  config.enabled = Rails.env.development? || Rails.env.test?

  # Raise exceptions in test environment (helps catch issues early)
  config.raise_on_violation = Rails.env.test?

  # Console output in development
  config.console_output = Rails.env.development?

  # Log violations to Rails logger
  config.log_violations = true

  # Security Configuration
  config.enable_explain_analysis = true      # Set to false to disable EXPLAIN entirely
  config.allow_explain_in_production = false # Enhanced security for production
  config.sanitize_sql_logs = true           # Remove sensitive data from logs
  config.show_sql_in_logs = true            # Show sanitized SQL in logs
  config.verbose_errors = Rails.env.development?  # Detailed errors only in dev

  # Performance thresholds
  config.max_rows_threshold = 10_000
  config.exclude_small_tables = true
  config.small_table_threshold = 100

  # Ignore certain query patterns
  config.ignored_patterns = [
    /SELECT 1/,           # Health checks
    /SHOW TABLES/,        # Schema queries
    /schema_migrations/   # Rails internals
  ]
end
```

## How It Works

### Why EXPLAIN Query Security Matters

SQL Senpai analyzes query performance by executing `EXPLAIN` statements on user queries. While this provides valuable insights, it also creates potential security vectors that must be addressed:

**Security Risks of EXPLAIN Queries:**
- **SQL Injection via EXPLAIN**: Malicious queries can exploit EXPLAIN execution to access sensitive data
- **Information Disclosure**: EXPLAIN output can reveal database schema and table structures
- **Resource Exhaustion**: Complex queries can consume excessive database resources
- **System Table Access**: Attackers might attempt to query system catalogs through EXPLAIN
- **Production Safety**: EXPLAIN queries in production could impact performance or expose data

**Real-World Attack Examples:**
```ruby
# Potential attacks that SQL Senpai blocks:
"SELECT * FROM users; DROP TABLE users;"  # Multiple statements
"SELECT * FROM users UNION SELECT password FROM admin"  # Data exfiltration
"SELECT * FROM information_schema.columns"  # Schema discovery
"SELECT id FROM users WHERE SLEEP(10)"  # DoS attacks
```

### Triple-Layer SQL Injection Protection

To address these risks, SQL Senpai implements a comprehensive security architecture:

```ruby
# LAYER 1: SQL Parser Validation
# Real AST parsing prevents all bypass attempts
result = SqlSenpai::ExplainAnalyzer.new.analyze_execution_plan(sql, connection)

# Blocks dangerous patterns:
"SELECT * FROM users; DROP TABLE users;"  # Multiple statements
"SELECT * FROM users UNION SELECT * FROM passwords"  # UNION attacks
"SELECT * FROM information_schema.tables"  # System table access
"SELECT * FROM users /*malicious comment*/"  # SQL comments
```

**Layer 1 - SQL Parser Validation:**
- Uses `pg_query` gem for real SQL parsing into Abstract Syntax Tree (AST)
- Validates query structure at the parser level (impossible to bypass)
- Blocks multiple statements, UNION operations, system table access
- Enforces complexity limits to prevent resource exhaustion

**Layer 2 - Read-Only Transaction Sandbox:**
- Executes EXPLAIN queries in isolated, read-only transactions
- Sets statement timeouts to prevent denial-of-service attacks
- Automatically rolls back all changes (no side effects possible)
- Database-specific optimizations for PostgreSQL, MySQL, SQLite

**Layer 3 - Environment-Based Restrictions:**
- Production safety controls (EXPLAIN disabled by default in production)
- Complete EXPLAIN disabling for maximum paranoia mode
- Configurable security policies per environment
- Sanitized logging to prevent credential exposure
- Graceful degradation when security features are restricted

### Composite Index Violations

Given a composite index on `(user_id, created_at, status)`:

```ruby
# ❌ BAD: Skips leftmost column - causes full table scan
Post.where(created_at: Date.today, status: 'published')

# ✅ GOOD: Uses leftmost prefix
Post.where(user_id: 123, created_at: Date.today)

# ❌ BAD: Skips middle column
Post.where(user_id: 123, status: 'published')

# ✅ GOOD: Uses all columns in order
Post.where(user_id: 123, created_at: Date.today, status: 'published')
```

### Function Wrapping

```ruby
# ❌ BAD: Function prevents index usage
User.where("YEAR(created_at) = ?", 2024)

# ✅ GOOD: Use range conditions instead
User.where(created_at: Date.new(2024, 1, 1)..Date.new(2024, 12, 31))
```

## Testing Integration

Add to your `spec/rails_helper.rb`:

```ruby
require 'sql_senpai/spec/support/sql_senpai_helpers'

RSpec.configure do |config|
  config.include SqlSenpaiTestHelpers
end
```

Use in your tests:

```ruby
describe UsersController do
  it "loads users efficiently", :check_index_violations do
    get :index
    expect(response).to be_successful
    # Automatically checks for violations
  end

  it "tracks specific violations" do
    violations = track_index_violations do
      User.where(email: 'test@example.com')
    end

    expect_no_index_violations
  end
end
```

## Understanding Violations

### Severity Levels

- **High**: Query will likely cause full table scan or severe performance issues
- **Medium**: Query is suboptimal but may still use partial index
- **Low**: Minor optimization opportunity

### Common Violations

1. **Leftmost Prefix Violation**: Most critical - prevents any index usage
2. **Column Skip Violation**: Reduces index effectiveness
3. **Function Wrapped Column**: Completely prevents index usage
4. **Inefficient Range Placement**: Limits index utilization

## Security Features in Detail

### Sanitized Logging

```ruby
# SQL logs are automatically sanitized
SqlSenpai.configuration.sanitize_sql_logs = true

# Original: "SELECT * FROM users WHERE email = 'sensitive@example.com'"
# Logged:   "SELECT * FROM users WHERE email = '[REDACTED]'"
```

### Maximum Security Mode

For environments that require absolute security and want to disable EXPLAIN queries entirely:

```ruby
SqlSenpai.configure do |config|
  # Completely disable EXPLAIN analysis (paranoid mode)
  config.enable_explain_analysis = false

  # SQL Senpai will still analyze queries for index violations
  # but won't execute any EXPLAIN statements
end

# Result when EXPLAIN is disabled:
analyzer = SqlSenpai::ExplainAnalyzer.new
result = analyzer.analyze_execution_plan(sql, connection)
# => { skipped: true, reason: "EXPLAIN analysis disabled by configuration", static_analysis_only: true }
```

## Analyzing Queries Manually

```ruby
# Analyze a specific query for performance
result = SqlSenpai.analyze(
  "SELECT * FROM users WHERE created_at > '2024-01-01'",
  User
)

puts result[:violations]
puts result[:suggestions]

# Analyze with security validation
analyzer = SqlSenpai::ExplainAnalyzer.new
security_result = analyzer.analyze_execution_plan(sql, connection)
puts security_result[:error] if security_result[:error]
```

## Development

After checking out the repo, run:

```bash
bundle install
rspec
```

## Contributing

1. Fork it
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Commit your changes (`git commit -am 'Add some feature'`)
4. Push to the branch (`git push origin my-new-feature`)
5. Create new Pull Request

## License

The gem is available as open source under the terms of the MIT License.

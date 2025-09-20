require 'pg_query'

module SqlSenpai
  class ExplainAnalyzer
    def analyze_execution_plan(sql, connection)
      return {} unless sql && connection

      # Check if EXPLAIN analysis is completely disabled
      unless SqlSenpai.configuration.enable_explain_analysis
        return {
          skipped: true,
          reason: "EXPLAIN analysis disabled by configuration",
          static_analysis_only: true
        }
      end

      # LAYER 3: Environment-based restrictions (Production Safety)
      if production_environment? && !SqlSenpai.configuration.allow_explain_in_production
        return {
          skipped: true,
          reason: "EXPLAIN disabled in production for security",
          static_analysis_only: true
        }
      end

      # LAYER 1: SQL Parser Validation (Strongest Protection)
      parsed_result = validate_sql_structure(sql)
      return parsed_result unless parsed_result[:valid]

      # LAYER 2: Read-Only Transaction Sandbox (Execution Safety)
      execute_explain_safely(sql, connection)
    end

    private

    # LAYER 3: Environment-based restrictions
    def production_environment?
      return Rails.env.production? if defined?(Rails)
      ENV['RAILS_ENV'] == 'production' || ENV['RACK_ENV'] == 'production'
    end

    def contains_sql_comments?(sql)
      # Check for line comments (-- comment)
      return true if sql.match?(/--/)

      # Check for block comments (/* comment */)
      return true if sql.match?(/\/\*.*?\*\//m)

      false
    end

    # LAYER 1: Real SQL Parser Validation (Strongest Protection)
    def validate_sql_structure(sql)
      begin
        # Pre-parsing security checks
        if contains_sql_comments?(sql)
          return { valid: false, error: "SQL comments not allowed" }
        end

        # Parse SQL into Abstract Syntax Tree using pg_query
        parsed = PgQuery.parse(sql)

        # Only allow single statements
        if parsed.tree.stmts.length > 1
          return { valid: false, error: "Multiple statements not allowed" }
        end

        # Get the statement from the AST
        stmt = parsed.tree.stmts.first.stmt

        # Only allow SELECT statements
        unless stmt.select_stmt
          return { valid: false, error: "Only SELECT statements allowed" }
        end

        # Validate the SELECT statement structure
        validate_select_statement(stmt.select_stmt)

      rescue PgQuery::ParseError => e
        return { valid: false, error: "Invalid SQL syntax" }
      end
    end

    def validate_select_statement(select_stmt)
      # Check for SET operations (UNION, EXCEPT, INTERSECT)
      if select_stmt.respond_to?(:op) && select_stmt.op != :SETOP_NONE
        return { valid: false, error: "SET operations (UNION/EXCEPT/INTERSECT) not allowed" }
      end

      # Check for subqueries depth (prevent complexity attacks)
      subquery_depth = calculate_subquery_depth(select_stmt)
      if subquery_depth > 3
        return { valid: false, error: "Query too complex (too many nested subqueries)" }
      end

      # Check for dangerous function calls in the AST
      if contains_dangerous_functions?(select_stmt)
        return { valid: false, error: "Dangerous function calls detected" }
      end

      # Check for system table access
      if accesses_system_tables?(select_stmt)
        return { valid: false, error: "System table access not allowed" }
      end

      { valid: true }
    end

    def calculate_subquery_depth(node, current_depth = 0)
      max_depth = current_depth

      # Recursively traverse the AST looking for subqueries
      if node.respond_to?(:rarg) && node.rarg&.select_stmt
        max_depth = [max_depth, calculate_subquery_depth(node.rarg.select_stmt, current_depth + 1)].max
      end

      if node.respond_to?(:larg) && node.larg&.select_stmt
        max_depth = [max_depth, calculate_subquery_depth(node.larg.select_stmt, current_depth + 1)].max
      end

      # Check WHERE clause for subqueries
      if node.respond_to?(:where_clause) && node.where_clause
        subquery_depth_in_where = find_subqueries_in_expression(node.where_clause, current_depth)
        max_depth = [max_depth, subquery_depth_in_where].max
      end

      max_depth
    end

    def find_subqueries_in_expression(expr, current_depth)
      return current_depth unless expr

      max_depth = current_depth

      # Handle direct SubLink nodes (subqueries in expressions)
      if expr.respond_to?(:sub_link) && expr.sub_link
        sub_link = expr.sub_link
        if sub_link.respond_to?(:subselect) && sub_link.subselect&.select_stmt
          # Found a subquery - recursively analyze it
          subquery_depth = calculate_subquery_depth(sub_link.subselect.select_stmt, current_depth + 1)
          max_depth = [max_depth, subquery_depth].max
        end
      end

      # Check A_Expr nodes (expressions like IN, =, etc.)
      if expr.respond_to?(:a_expr) && expr.a_expr
        a_expr = expr.a_expr
        if a_expr.respond_to?(:rexpr) && a_expr.rexpr
          depth = find_subqueries_in_expression(a_expr.rexpr, current_depth)
          max_depth = [max_depth, depth].max
        end
        if a_expr.respond_to?(:lexpr) && a_expr.lexpr
          depth = find_subqueries_in_expression(a_expr.lexpr, current_depth)
          max_depth = [max_depth, depth].max
        end
      end

      # Recursively check other expression types
      if expr.respond_to?(:args) && expr.args
        expr.args.each do |arg|
          depth = find_subqueries_in_expression(arg, current_depth)
          max_depth = [max_depth, depth].max
        end
      end

      max_depth
    end

    def contains_dangerous_functions?(select_stmt)
      # List of dangerous function names to block
      dangerous_functions = %w[
        load_file outfile dumpfile
        sleep benchmark pg_sleep
        exec execute xp_cmdshell
        eval system
        waitfor_delay waitfor_time
        dbms_pipe dbms_lock
        user_objects user_tables
        version current_user
      ]

      traverse_ast_for_functions(select_stmt, dangerous_functions)
    end

    def traverse_ast_for_functions(node, dangerous_functions)
      return false unless node

      # Check if this node contains function calls
      if node.respond_to?(:target_list) && node.target_list
        node.target_list.each do |target|
          return true if check_node_for_functions(target, dangerous_functions)
        end
      end

      # Check WHERE clause
      if node.respond_to?(:where_clause) && node.where_clause
        return true if check_node_for_functions(node.where_clause, dangerous_functions)
      end

      # Check FROM clause
      if node.respond_to?(:from_clause) && node.from_clause
        node.from_clause.each do |from_item|
          return true if check_node_for_functions(from_item, dangerous_functions)
        end
      end

      false
    end

    def check_node_for_functions(node, dangerous_functions)
      return false unless node

      # Check for function calls in expressions
      if node.respond_to?(:func_call) && node.func_call
        func_name = extract_function_name(node.func_call)
        return true if func_name && dangerous_functions.include?(func_name.downcase)
      end

      # Check ResTarget nodes (SELECT list items)
      if node.respond_to?(:res_target) && node.res_target&.val
        return true if check_node_for_functions(node.res_target.val, dangerous_functions)
      end

      # Check A_Expr nodes (expressions)
      if node.respond_to?(:a_expr) && node.a_expr
        expr = node.a_expr
        return true if expr.lexpr && check_node_for_functions(expr.lexpr, dangerous_functions)
        return true if expr.rexpr && check_node_for_functions(expr.rexpr, dangerous_functions)
      end

      # Recursively check nested structures
      if node.respond_to?(:args) && node.args
        node.args.each do |arg|
          return true if check_node_for_functions(arg, dangerous_functions)
        end
      end

      false
    end

    def extract_function_name(func_call)
      return nil unless func_call.respond_to?(:funcname)

      # Function name is typically in an array of String nodes
      func_call.funcname&.first&.respond_to?(:string) ? func_call.funcname.first.string.sval : nil
    end

    def accesses_system_tables?(select_stmt)
      # Check if query accesses system tables
      return false unless select_stmt.respond_to?(:from_clause) && select_stmt.from_clause

      select_stmt.from_clause.each do |from_item|
        if from_item.respond_to?(:range_var) && from_item.range_var
          range_var = from_item.range_var
          table_name = range_var.relname.downcase
          schema_name = range_var.schemaname&.downcase

          # Block access to system schemas/tables
          if schema_name && schema_name.match?(/^(information_schema|pg_|mysql|sys)/)
            return true
          end

          # Also check table names for system tables without explicit schema
          if table_name.start_with?('information_schema', 'pg_', 'mysql', 'sys')
            return true
          end
        end
      end

      false
    end

    # LAYER 2: Read-Only Transaction Sandbox (Execution Safety)
    def execute_explain_safely(sql, connection)
      # Validate connection before use
      unless valid_connection?(connection)
        return { error: "Invalid database connection" }
      end

      begin
        result = nil

        # Execute in read-only transaction with timeouts
        connection.transaction do
          # Set read-only mode (prevents any data modification)
          connection.execute("SET TRANSACTION READ ONLY") if supports_read_only?(connection)

          # Set statement timeout (prevents DoS attacks)
          set_statement_timeout(connection, 5) # 5 second timeout

          # Build EXPLAIN query
          explain_sql = build_explain_query(sql, connection.adapter_name)

          # Execute EXPLAIN
          result = connection.exec_query(explain_sql)

          # Always rollback (ensures no side effects)
          raise ActiveRecord::Rollback
        end

        # Parse result outside transaction to ensure it's available
        parse_explain_result(result, connection.adapter_name)

      rescue ActiveRecord::Rollback
        # Expected rollback - parse the result
        parse_explain_result(result, connection.adapter_name)
      rescue => e
        handle_explain_error(e)
      end
    end

    def valid_connection?(connection)
      return false unless connection
      return false unless connection.respond_to?(:adapter_name)
      return false unless connection.respond_to?(:execute)
      return false unless connection.respond_to?(:transaction)
      return false unless connection.respond_to?(:exec_query)

      # Ensure it's an ActiveRecord connection
      connection.is_a?(ActiveRecord::ConnectionAdapters::AbstractAdapter)
    rescue => e
      # If any check fails, consider connection invalid
      false
    end

    def supports_read_only?(connection)
      # Not all database adapters support read-only transactions
      adapter_name = connection.adapter_name.downcase
      !adapter_name.include?('sqlite') && !adapter_name.include?('mysql')
    end

    def set_statement_timeout(connection, seconds)
      case connection.adapter_name.downcase
      when /postgresql/
        connection.execute("SET statement_timeout = '#{seconds}s'")
      when /mysql/
        connection.execute("SET SESSION max_execution_time = #{seconds * 1000}") # milliseconds
      # SQLite doesn't have statement timeout
      end
    rescue
      # Ignore timeout setting errors - not all versions support it
    end

    def build_explain_query(sql, adapter_name)
      case adapter_name.downcase
      when /sqlite/
        "EXPLAIN QUERY PLAN #{sql}"
      when /postgresql/
        "EXPLAIN (ANALYZE false, BUFFERS false, TIMING false) #{sql}"
      when /mysql/
        "EXPLAIN FORMAT=JSON #{sql}"
      else
        "EXPLAIN #{sql}"
      end
    end

    def handle_explain_error(error)
      error_message = if SqlSenpai.configuration.verbose_errors
                       "EXPLAIN query failed: #{error.message}"
                     else
                       "EXPLAIN query failed"
                     end
      { error: error_message }
    end

    def parse_explain_result(result, adapter_name)
      case adapter_name.downcase
      when /mysql/
        parse_mysql_explain(result)
      when /postgresql/
        parse_postgresql_explain(result)
      when /sqlite/
        parse_sqlite_explain(result)
      else
        parse_generic_explain(result)
      end
    end

    def parse_mysql_explain(result)
      return {} if result.rows.empty?

      first_row = result.first

      {
        adapter: 'mysql',
        uses_index: first_row['type'] != 'ALL',
        table_scan: first_row['type'] == 'ALL',
        index_scan: first_row['type'] == 'index',
        index_used: first_row['key'],
        possible_keys: first_row['possible_keys'],
        rows_examined: first_row['rows'].to_i,
        extra_info: first_row['Extra'],
        has_filesort: first_row['Extra']&.include?('Using filesort'),
        has_temporary: first_row['Extra']&.include?('Using temporary'),
        using_where: first_row['Extra']&.include?('Using where'),
        using_index: first_row['Extra']&.include?('Using index'),
        select_type: first_row['select_type'],
        access_type: first_row['type']
      }
    end

    def parse_postgresql_explain(result)
      # PostgreSQL EXPLAIN output is different - it's text-based
      explain_text = result.rows.map { |row| row.values.join(' ') }.join("\n")

      {
        adapter: 'postgresql',
        uses_index: !explain_text.include?('Seq Scan'),
        table_scan: explain_text.include?('Seq Scan'),
        index_scan: explain_text.include?('Index Scan') || explain_text.include?('Index Only Scan'),
        bitmap_scan: explain_text.include?('Bitmap'),
        explain_text: explain_text,
        cost_estimate: extract_cost_from_postgres(explain_text)
      }
    end

    def parse_sqlite_explain(result)
      # SQLite EXPLAIN QUERY PLAN returns: [id, parent, notused, detail]
      operations = result.rows.map do |row|
        if row.is_a?(Array) && row.length >= 4
          row[3]  # detail column is at index 3
        else
          row.respond_to?(:values) ? row.values.join(' ') : row.to_s
        end
      end

      {
        adapter: 'sqlite',
        uses_index: operations.any? { |op| op.include?('USING INDEX') || op.include?('USING COVERING INDEX') },
        table_scan: operations.any? { |op| op.include?('SCAN') && !op.include?('USING INDEX') },
        index_scan: operations.any? { |op| op.include?('SEARCH') || op.include?('USING INDEX') },
        operations: operations
      }
    end

    def parse_generic_explain(result)
      # Fallback for unknown adapters
      {
        adapter: 'unknown',
        raw_result: result.to_a
      }
    end

    def extract_cost_from_postgres(explain_text)
      cost_match = explain_text.match(/cost=(\d+\.\d+)\.\.(\d+\.\d+)/)
      if cost_match
        {
          startup_cost: cost_match[1].to_f,
          total_cost: cost_match[2].to_f
        }
      else
        {}
      end
    end
  end
end
module SqlSenpai
  class QueryAnalyzer
    # SQL parsing patterns
    FUNCTION_PATTERN = /(\w+)\s*\(\s*([^)]+)\s*\)/i
    WHERE_PATTERN = /WHERE\s+(.+?)(?:\s+ORDER\s+BY|\s+GROUP\s+BY|\s+LIMIT|\s*$)/mi

    def analyze(sql, model_class)
      return [] unless sql && model_class

      violations = []

      # Skip if this is a small table or excluded pattern
      return violations if skip_analysis?(sql, model_class)

      parsed_conditions = parse_where_conditions(sql)
      model_indexes = extract_composite_indexes(model_class)

      model_indexes.each do |index|
        violations.concat(check_leftmost_prefix_violation(parsed_conditions, index))
        violations.concat(check_column_skipping_violation(parsed_conditions, index))
      end

      violations.concat(check_function_wrapping(sql, model_class))
      violations.concat(check_range_condition_placement(parsed_conditions, model_indexes))

      violations.compact
    end

    private

    def skip_analysis?(sql, model_class)
      # Skip small tables if configured
      if SqlSenpai.configuration.exclude_small_tables
        table_size = model_class.count rescue 0
        return true if table_size < SqlSenpai.configuration.small_table_threshold
      end

      # Skip ignored patterns
      SqlSenpai.configuration.ignored_patterns.any? { |pattern| sql =~ pattern }
    end

    def parse_where_conditions(sql)
      where_match = sql.match(WHERE_PATTERN)
      return [] unless where_match

      where_clause = where_match[1]
      conditions = []

      # Split on AND/OR first, then parse each condition
      condition_parts = where_clause.split(/\s+(?:AND|OR)\s+/i)

      condition_parts.each do |part|
        # Match column operator value pattern
        if match = part.match(/^\s*(\w+)\s*([=<>!]+|LIKE|IN|BETWEEN)\s*(.+?)\s*$/i)
          column, operator, value = match[1], match[2], match[3]

          conditions << {
            column: column.downcase,
            operator: operator.upcase,
            value: value.strip,
            is_range: ['>', '<', '>=', '<=', 'BETWEEN'].include?(operator.upcase)
          }
        end
      end

      conditions
    end

    def extract_composite_indexes(model_class)
      return [] unless model_class.respond_to?(:connection)

      indexes = model_class.connection.indexes(model_class.table_name)

      # Only return composite indexes (more than one column)
      indexes.select { |index| index.columns.size > 1 }.map do |index|
        {
          name: index.name,
          columns: index.columns.map(&:downcase),
          unique: index.unique
        }
      end
    end

    def check_leftmost_prefix_violation(conditions, index)
      query_columns = conditions.map { |c| c[:column] }
      leftmost_column = index[:columns].first

      # Check if the leftmost column is missing from the query
      unless query_columns.include?(leftmost_column)
        return [{
          type: :leftmost_prefix_violation,
          severity: :high,
          message: "Query doesn't use leftmost column '#{leftmost_column}' of composite index '#{index[:name]}'",
          suggestion: "Add '#{leftmost_column}' to your WHERE clause or create a more suitable index",
          index_name: index[:name],
          index_columns: index[:columns],
          missing_leftmost: leftmost_column,
          query_columns: query_columns
        }]
      end

      []
    end

    def check_column_skipping_violation(conditions, index)
      query_columns = conditions.map { |c| c[:column] }
      violations = []

      # Check for gaps in index usage
      used_prefix_length = 0
      index[:columns].each_with_index do |col, idx|
        if query_columns.include?(col)
          used_prefix_length = idx + 1
        else
          break
        end
      end

      # Check if there are columns used after a gap
      remaining_columns = index[:columns][used_prefix_length..-1]
      skipped_but_used = remaining_columns & query_columns

      if skipped_but_used.any?
        skipped_columns = index[:columns][used_prefix_length...index[:columns].index(skipped_but_used.first)]

        violations << {
          type: :column_skip_violation,
          severity: :medium,
          message: "Query skips column(s) '#{skipped_columns.join(', ')}' in composite index '#{index[:name]}'",
          suggestion: "Include intermediate columns #{skipped_columns.join(', ')} or create a more specific index",
          index_name: index[:name],
          index_columns: index[:columns],
          skipped_columns: skipped_columns,
          query_columns: query_columns
        }
      end

      violations
    end

    def check_function_wrapping(sql, model_class)
      violations = []
      indexed_columns = get_all_indexed_columns(model_class)

      sql.scan(FUNCTION_PATTERN) do |function_name, column_expr|
        # Extract column name from the expression
        column_match = column_expr.match(/(\w+)/)
        next unless column_match

        column_name = column_match[1].downcase

        if indexed_columns.include?(column_name)
          violations << {
            type: :function_wrapped_column,
            severity: :high,
            message: "Function '#{function_name}' applied to indexed column '#{column_name}' prevents index usage",
            suggestion: generate_function_alternative(function_name, column_name),
            column: column_name,
            function: function_name
          }
        end
      end

      violations
    end

    def check_range_condition_placement(conditions, indexes)
      violations = []

      indexes.each do |index|
        query_conditions = conditions.select { |c| index[:columns].include?(c[:column]) }
        next if query_conditions.empty?

        # Find the first range condition in the index order
        first_range_position = nil
        index[:columns].each_with_index do |col, idx|
          condition = query_conditions.find { |c| c[:column] == col }
          if condition && condition[:is_range]
            first_range_position = idx
            break
          end
        end

        next unless first_range_position

        # Check if there are equality conditions after the range condition
        remaining_columns = index[:columns][(first_range_position + 1)..-1]
        unused_equality_conditions = query_conditions.select do |c|
          remaining_columns.include?(c[:column]) && !c[:is_range]
        end

        if unused_equality_conditions.any?
          violations << {
            type: :inefficient_range_placement,
            severity: :medium,
            message: "Range condition on '#{index[:columns][first_range_position]}' prevents usage of subsequent index columns",
            suggestion: "Consider reordering index columns to place range conditions last",
            index_name: index[:name],
            index_columns: index[:columns],
            range_column: index[:columns][first_range_position],
            unused_columns: unused_equality_conditions.map { |c| c[:column] }
          }
        end
      end

      violations
    end

    def get_all_indexed_columns(model_class)
      return [] unless model_class.respond_to?(:connection)

      indexes = model_class.connection.indexes(model_class.table_name)
      indexes.flat_map(&:columns).map(&:downcase).uniq
    end

    def generate_function_alternative(function_name, column_name)
      case function_name.upcase
      when 'YEAR'
        "Use range conditions: WHERE #{column_name} BETWEEN 'YYYY-01-01' AND 'YYYY-12-31'"
      when 'DATE'
        "Use range conditions: WHERE #{column_name} BETWEEN 'YYYY-MM-DD 00:00:00' AND 'YYYY-MM-DD 23:59:59'"
      when 'MONTH'
        "Use range conditions for the specific month instead of MONTH() function"
      else
        "Avoid wrapping indexed columns in functions; use range conditions instead"
      end
    end
  end
end
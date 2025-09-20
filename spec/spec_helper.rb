require 'bundler/setup'
require 'sql_senpai'
require 'active_record'
require 'sqlite3'

# Set up test database
ActiveRecord::Base.establish_connection(
  adapter: 'sqlite3',
  database: ':memory:'
)

# Create test schema
ActiveRecord::Schema.define do
  create_table :users do |t|
    t.string :email
    t.string :name
    t.integer :age
    t.string :status
    t.timestamps
  end

  create_table :posts do |t|
    t.integer :user_id
    t.string :title
    t.string :status
    t.text :content
    t.timestamps
  end

  add_index :users, [:email, :created_at]
  add_index :users, [:status, :age, :created_at]
  add_index :posts, [:user_id, :created_at, :status]
end

# Define test models
class User < ActiveRecord::Base
end

class Post < ActiveRecord::Base
  belongs_to :user
end

# Load support files
Dir[File.join(File.dirname(__FILE__), 'support', '**', '*.rb')].each { |f| require f }

RSpec.configure do |config|
  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end

  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
  end

  config.shared_context_metadata_behavior = :apply_to_host_groups
  config.filter_run_when_matching :focus
  config.example_status_persistence_file_path = "spec/examples.txt"
  config.disable_monkey_patching!
  config.warnings = true

  if config.files_to_run.one?
    config.default_formatter = "doc"
  end

  config.order = :random
  Kernel.srand config.seed

  # Reset configuration and violations before each test
  config.before(:each) do
    SqlSenpai.configuration = SqlSenpai::Configuration.new
    # Disable small table exclusion for tests since we're using empty test tables
    SqlSenpai.configuration.exclude_small_tables = false
    SqlSenpai.reset_violations
  end
end
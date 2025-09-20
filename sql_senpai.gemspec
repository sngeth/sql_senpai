# sql_senpai.gemspec
Gem::Specification.new do |spec|
  spec.name          = "sql_senpai"
  spec.version       = "0.1.0"
  spec.authors       = ["sngeth"]
  spec.email         = ["sngeth@example.com"]

  spec.summary       = "Your wise SQL mentor - detects inefficient database queries 🎌"
  spec.description   = "A Rails gem that identifies composite index violations and suggests optimizations to prevent full table scans. Notice me, SQL-senpai!"
  spec.homepage      = "https://github.com/sngeth/sql_senpai"
  spec.license       = "MIT"

  spec.files         = Dir["lib/**/*", "README.md", "LICENSE.txt"]
  spec.require_paths = ["lib"]

  spec.add_dependency "activerecord", ">= 6.0"
  spec.add_dependency "activesupport", ">= 6.0"
  spec.add_dependency "pg_query", "~> 5.0"

  spec.add_development_dependency "rspec", "~> 3.0"
  spec.add_development_dependency "sqlite3", ">= 1.4"
end
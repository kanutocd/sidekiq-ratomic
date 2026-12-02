# frozen_string_literal: true

require_relative "lib/sidekiq/ratomic/version"

Gem::Specification.new do |spec|
  spec.name = "sidekiq-ratomic"
  spec.version = Sidekiq::Ratomic::VERSION
  spec.authors = ["Ken C. Demanawa"]
  spec.email = ["kenneth.c.demanawa@gmail.com"]

  spec.summary = "Collect and aggregate Sidekiq GVL metrics using Ratomic"
  spec.description =
    "sidekiq-ratomic collects Sidekiq job, queue, worker, and GVL metrics with " \
    "Ratomic. It aggregates measurements from existing GVL instrumentation " \
    "providers and reports sustained contention through an injectable timing " \
    "probe; it does not provide automatic Sidekiq concurrency tuning."
  spec.homepage = "https://github.com/kanutocd/sidekiq-ratomic"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"
  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/kanutocd/sidekiq-ratomic/tree/main"
  spec.metadata["changelog_uri"] = "https://github.com/kanutocd/sidekiq-ratomic/blob/main/CHANGELOG.md"

  # Uncomment the line below to require MFA for gem pushes.
  # This helps protect your gem from supply chain attacks by ensuring
  # no one can publish a new version without multi-factor authentication.
  # See: https://guides.rubygems.org/mfa-requirement-opt-in/
  # spec.metadata["rubygems_mfa_required"] = "true"

  # Specify which files should be added to the gem when it is released.
  # The `git ls-files -z` loads the files in the RubyGem that have been added into git.
  gemspec = File.basename(__FILE__)
  spec.files = IO.popen(%w[git ls-files -z], chdir: __dir__, err: IO::NULL) do |ls|
    ls.readlines("\x0", chomp: true).reject do |f|
      (f == gemspec) ||
        f.start_with?(*%w[bin/ Gemfile .gitignore test/ .github/ .rubocop.yml])
    end
  end
  spec.bindir = "exe"
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  spec.add_dependency "ratomic", ">= 0.4.3"
  spec.add_dependency "sidekiq", ">= 7.0"

  # For more information and examples about making a new gem, check out our
  # guide at: https://guides.rubygems.org/make-your-own-gem/
end

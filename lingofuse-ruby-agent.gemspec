# frozen_string_literal: true

require_relative 'lib/z_agenthub/client'

Gem::Specification.new do |spec|
  spec.name = 'lingofuse-ruby-agent'
  spec.version = '1.0.0'
  spec.authors = ['老张']
  spec.email = ['passbyyou888@outlook.com']
  spec.summary = 'Official Ruby client for Z-AgentHub over the unified LingoFuse JSON protocol'
  spec.description = 'Typed Ruby client and interoperability probe for Z-AgentHub. It contains no model runtime or agent loop.'
  spec.homepage = 'https://github.com/PassByYou888/LingoFuse-rubyAgent'
  spec.license = 'MIT'
  spec.required_ruby_version = '>= 4.0'
  spec.files = Dir['lib/**/*.rb', 'bin/**/*.rb', 'README*.md', 'LICENSE', 'THIRD_PARTY_NOTICES.md']
  spec.bindir = 'bin'
  spec.executables = ['z_agenthub_probe.rb']
  spec.require_paths = ['lib']
end
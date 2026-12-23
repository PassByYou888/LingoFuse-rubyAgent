#!/usr/bin/env ruby
# frozen_string_literal: true

# Interoperability probe for LingoFuse-rubyAgent.

require 'json'
require 'optparse'
require_relative '../lib/z_agenthub'

def env_or(name, fallback)
  value = ENV[name].to_s.strip
  value.empty? ? fallback : value
end

options = {
  endpoint: env_or('Z_AGENTHUB_ENDPOINT', ZAgentHub::DEFAULT_ENDPOINT),
  app: env_or('Z_AGENTHUB_APP', ZAgentHub::DEFAULT_APP_NAME),
  token: ENV.fetch('Z_AGENTHUB_TOKEN', '').to_s,
  timeout: 10_000,
  session: env_or('Z_AGENTHUB_SESSION', ''),
  title: 'ruby-agent probe',
  keep_session: false,
  delete_session: false,
  chat: ''
}

OptionParser.new do |parser|
  parser.banner = 'Usage: z_agenthub_probe.rb [options]'
  parser.on('--endpoint ADDR', 'LingoFuse endpoint') { |v| options[:endpoint] = v }
  parser.on('--app APP', 'Target application name') { |v| options[:app] = v }
  parser.on('--token TOKEN', 'Optional auth token') { |v| options[:token] = v }
  parser.on('--timeout MS', Integer, 'Timeout in milliseconds') { |v| options[:timeout] = v }
  parser.on('--session ID', 'Existing session id') { |v| options[:session] = v }
  parser.on('--title TEXT', 'New session title') { |v| options[:title] = v }
  parser.on('--keep-session', 'Keep the created session') { options[:keep_session] = true }
  parser.on('--delete-session', 'Delete the session before exit') { options[:delete_session] = true }
  parser.on('--chat MESSAGE', 'Optional chat message') { |v| options[:chat] = v }
end.parse!

def slice_len(value)
  value.is_a?(Array) ? value.length : 0
end

def bool_value(value)
  value == true
end

def run_probe(options)
  timeout_ms = options[:timeout].to_i.positive? ? options[:timeout].to_i : 10_000
  client = ZAgentHub::Client.new(
    ZAgentHub::Options.new(
      endpoint: options[:endpoint],
      app_name: options[:app],
      timeout_ms: timeout_ms,
      token: options[:token]
    )
  )
  begin
    client.connect
    info = client.service_info
    health = client.health
    manifest = client.manifest
    tools = client.tools

    created_here = false
    session_id = options[:session].to_s.strip
    if session_id.empty?
      created = client.create_session(options[:title], 'default')
      session_id = created.id
      created_here = true
    end

    session = client.get_session(session_id)
    listed = client.list_sessions(100)
    list_contains = listed.sessions.any? { |item| item.id == session_id }

    result = {
      'language' => 'ruby',
      'client' => 'LingoFuse-rubyAgent',
      'endpoint' => options[:endpoint],
      'app' => options[:app],
      'service' => info['name'],
      'version' => info['version'],
      'app_name' => info['app_name'],
      'apis_count' => slice_len(info['apis']),
      'health_ok' => bool_value(health['ok']),
      'manifest_kind' => manifest['kind'],
      'tools_count' => slice_len(tools['tools']),
      'session_id' => session.id,
      'session_title' => session.title,
      'session_ok' => session.id == session_id,
      'list_count' => listed.count,
      'list_contains_session' => list_contains,
      'roundtrip' => true
    }

    unless options[:chat].to_s.strip.empty?
      begin
        chat_result = client.chat(options[:chat], ZAgentHub::ChatOptions.new(session_id: session_id))
        result['chat_ok'] = true
        result['chat_task_id'] = chat_result.task_id
        result['chat_answer'] = chat_result.answer
      rescue StandardError => e
        result['chat_ok'] = false
        result['chat_error'] = e.message
      end
    end

    if (created_here && !options[:keep_session]) || options[:delete_session]
      client.delete_session(session_id)
      result['session_deleted'] = true
    end

    result
  ensure
    client.close
  end
end

begin
  puts JSON.generate(run_probe(options))
rescue StandardError => e
  puts JSON.generate({ 'error' => e.message })
  exit 1
end
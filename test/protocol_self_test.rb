# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/z_agenthub'

class FakeTransport
  attr_reader :calls, :closed

  def initialize(&handler)
    @handler = handler
    @calls = []
    @closed = 0
  end

  def call(api_name, payload, timeout_ms)
    @calls << [api_name, payload.dup, timeout_ms]
    @handler.call(api_name, payload, timeout_ms)
  end

  def close
    @closed += 1
  end
end

def ok_envelope(data = {})
  { 'ok' => true, 'status' => 200, 'data' => data }
end

class RubyClientTests < Minitest::Test
  def test_normalize_options
    opts = ZAgentHub.normalize_options(
      ZAgentHub::Options.new(endpoint: '  ', app_name: ' ', timeout_ms: 0, token: ' t ')
    )
    assert_equal ZAgentHub::DEFAULT_ENDPOINT, opts.endpoint
    assert_equal ZAgentHub::DEFAULT_APP_NAME, opts.app_name
    assert_equal 10_000, opts.timeout_ms
    assert_equal 't', opts.token
    assert_equal ZAgentHub::DEFAULT_ENDPOINT, ZAgentHub.normalize_options.endpoint
  end

  def test_service_info_returns_direct_object
    info = { 'name' => 'z-agenthub', 'version' => '1.1.1', 'apis' => ['health'] }
    transport = FakeTransport.new do |api, _payload, _timeout|
      assert_equal 'service_info', api
      info
    end
    client = ZAgentHub::Client.new(transport: transport)
    assert_equal info, client.service_info
  end

  def test_token_injection_and_caller_token_precedence
    transport = FakeTransport.new { |_api, _payload, _timeout| ok_envelope({ 'ok' => true }) }
    client = ZAgentHub::Client.new(
      ZAgentHub::Options.new(token: 'client-token', timeout_ms: 1234),
      transport: transport
    )
    assert_equal({ 'ok' => true }, client.health)
    client.call_raw('health', { 'token' => 'caller-token' })
    assert_equal 'client-token', transport.calls[0][1]['token']
    assert_equal 1234, transport.calls[0][2]
    assert_equal 'caller-token', transport.calls[1][1]['token']
  end

  def test_error_envelope_maps_to_api_error
    transport = FakeTransport.new do |_api, _payload, _timeout|
      { 'ok' => false, 'status' => 401, 'error' => 'invalid token', 'data' => { 'detail' => 'bad' } }
    end
    client = ZAgentHub::Client.new(transport: transport)
    err = assert_raises(ZAgentHub::APIError) { client.manifest }
    assert_equal 'manifest', err.api
    assert_equal 'API_ERROR', err.code
    assert_equal 401, err.status
    assert_equal 'invalid token', err.message
    assert_equal({ 'detail' => 'bad' }, err.payload['data'])
  end

  def test_invalid_envelope_errors
    client = ZAgentHub::Client.new(
      transport: FakeTransport.new { |_a, _p, _t| { 'status' => 200 } }
    )
    err = assert_raises(ZAgentHub::APIError) { client.health }
    assert_equal 'INVALID_RESPONSE', err.code

    client = ZAgentHub::Client.new(
      transport: FakeTransport.new { |_a, _p, _t| ok_envelope(['not', 'object']) }
    )
    err = assert_raises(ZAgentHub::APIError) { client.tools }
    assert_equal 'INVALID_RESPONSE', err.code

    empty = ZAgentHub::Client.new(
      transport: FakeTransport.new { |_a, _p, _t| {} }
    )
    err = assert_raises(ZAgentHub::APIError) { empty.call_raw(' ') }
    assert_equal 'INVALID_ARGUMENT', err.code
  end

  def test_session_lifecycle
    sessions = {}
    transport = FakeTransport.new do |api, payload, _timeout|
      case api
      when 'create_session'
        sid = 'sess_rb_test'
        sessions[sid] = {
          'id' => sid, 'title' => payload['title'], 'agent' => payload['agent']
        }
        ok_envelope({ 'session' => sessions[sid] })
      when 'list_sessions'
        items = sessions.values
        ok_envelope({ 'sessions' => items, 'count' => items.length })
      when 'get_session'
        ok_envelope({ 'session' => sessions[payload['session_id']] })
      when 'delete_session'
        sessions.delete(payload['session_id'])
        ok_envelope({ 'deleted' => true })
      else
        ok_envelope({})
      end
    end
    client = ZAgentHub::Client.new(transport: transport)
    created = client.create_session('ruby demo')
    assert_instance_of ZAgentHub::Session, created
    assert_equal 'sess_rb_test', created.id
    assert_equal 'default', created.agent
    listed = client.list_sessions(50)
    assert_equal 1, listed.count
    assert_equal created.id, listed.sessions[0].id
    assert_equal 'ruby demo', client.get_session(created.id).title
    client.delete_session(created.id)
    assert_equal 0, client.list_sessions.count
  end

  def test_chat_normalization_and_answer_extraction
    transport = FakeTransport.new do |api, payload, _timeout|
      assert_equal 'chat', api
      assert_equal 'hello', payload['message']
      assert_equal true, payload['wait']
      assert_equal 's1', payload['session_id']
      assert_equal 'default', payload['agent']
      ok_envelope(
        {
          'session_id' => 's1',
          'task_id' => 'task_1',
          'task' => { 'id' => 'task_1', 'status' => 'done', 'result' => { 'answer' => 'hi' } }
        }
      )
    end
    client = ZAgentHub::Client.new(transport: transport)
    result = client.chat('hello', ZAgentHub::ChatOptions.new(session_id: 's1', agent: 'default'))
    assert_equal 's1', result.session_id
    assert_equal 'task_1', result.task_id
    assert_equal 'done', result.task.status
    assert_equal 'hi', result.answer
    assert_equal 'top', ZAgentHub.extract_answer(ZAgentHub::Task.new(id: 'x', answer: 'top'))
  end

  def test_chat_without_wait_and_missing_task_id
    captured = {}
    transport = FakeTransport.new do |_api, payload, _timeout|
      captured.merge!(payload)
      ok_envelope({ 'session_id' => 's1', 'task' => { 'id' => 't', 'answer' => 'a' } })
    end
    client = ZAgentHub::Client.new(transport: transport)
    result = client.chat('x', ZAgentHub::ChatOptions.new(session_id: 's1', wait: false))
    assert_equal false, captured['wait']
    assert_equal 't', result.task_id
    assert_equal 'a', result.answer

    empty = ZAgentHub::Client.new(
      transport: FakeTransport.new { |_a, _p, _t| ok_envelope({ 'session_id' => 's1', 'task' => {} }) }
    )
    err = assert_raises(ZAgentHub::APIError) { empty.chat('x') }
    assert_equal 'INVALID_RESPONSE', err.code
  end

  def test_close_is_idempotent
    transport = FakeTransport.new { |_a, _p, _t| ok_envelope({}) }
    client = ZAgentHub::Client.new(transport: transport)
    client.close
    client.close
    assert_equal 1, transport.closed
  end
end
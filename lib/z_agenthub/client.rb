# frozen_string_literal: true

# Typed Ruby client for Z-AgentHub over LingoFuse JSON Call.
# This client contains no model runtime, agent loop or provider gateway.

require 'json'
require 'thread'

module ZAgentHub
  DEFAULT_ENDPOINT = 'ipc:z_agenthub'
  DEFAULT_APP_NAME = 'ZAgentHub'
  DEFAULT_TIMEOUT_MS = 10_000

  # Connection options for a Z-AgentHub client.
  Options = Struct.new(:endpoint, :app_name, :timeout_ms, :token, keyword_init: true) do
    def initialize(endpoint: DEFAULT_ENDPOINT, app_name: DEFAULT_APP_NAME,
                   timeout_ms: DEFAULT_TIMEOUT_MS, token: '')
      super(
        endpoint: endpoint,
        app_name: app_name,
        timeout_ms: timeout_ms,
        token: token
      )
    end
  end

  # Return normalized options using protocol defaults.
  def self.normalize_options(options = nil)
    opts = options || Options.new
    endpoint = (opts.endpoint || '').to_s.strip
    endpoint = DEFAULT_ENDPOINT if endpoint.empty?
    app_name = (opts.app_name || '').to_s.strip
    app_name = DEFAULT_APP_NAME if app_name.empty?
    timeout_ms = (opts.timeout_ms || 0).to_i
    timeout_ms = DEFAULT_TIMEOUT_MS if timeout_ms <= 0
    token = (opts.token || '').to_s.strip
    Options.new(
      endpoint: endpoint,
      app_name: app_name,
      timeout_ms: timeout_ms,
      token: token
    )
  end

  # Raised for protocol, transport and service errors.
  class APIError < StandardError
    attr_reader :api, :code, :status, :payload, :detail

    def initialize(message, api: '', code: 'API_ERROR', status: 0, payload: nil)
      super(message)
      @detail = message.to_s
      @api = api
      @code = code
      @status = (status || 0).to_i
      @payload = payload
    end

    def message
      @detail
    end

    def to_s
      if @status != 0
        "agenthub: #{@detail} (API #{@api}, status #{@status})"
      elsif !@api.empty?
        "agenthub: #{@detail} (API #{@api})"
      else
        "agenthub: #{@detail}"
      end
    end
  end

  # A Z-AgentHub conversation session.
  class Session
    attr_accessor :id, :title, :agent, :created_at, :updated_at, :messages

    def initialize(id: '', title: '', agent: '', created_at: '', updated_at: '',
                   messages: [])
      @id = id.to_s
      @title = title.to_s
      @agent = agent.to_s
      @created_at = created_at.to_s
      @updated_at = updated_at.to_s
      @messages = messages.is_a?(Array) ? messages : []
    end

    def self.from_hash(raw)
      raw = {} unless raw.is_a?(Hash)
      messages = raw['messages']
      new(
        id: raw['id'] || '',
        title: raw['title'] || '',
        agent: raw['agent'] || '',
        created_at: raw['created_at'] || '',
        updated_at: raw['updated_at'] || '',
        messages: messages.is_a?(Array) ? messages : []
      )
    end
  end

  # Response of list_sessions.
  SessionList = Struct.new(:sessions, :count, keyword_init: true)

  # A Z-AgentHub task record.
  class Task
    attr_accessor :id, :status, :result, :error, :answer

    def initialize(id: '', status: '', result: {}, error: '', answer: '')
      @id = id.to_s
      @status = status.to_s
      @result = result.is_a?(Hash) ? result : {}
      @error = error.to_s
      @answer = answer.to_s
    end

    def self.from_hash(raw)
      raw = {} unless raw.is_a?(Hash)
      new(
        id: raw['id'] || '',
        status: raw['status'] || '',
        result: raw['result'].is_a?(Hash) ? raw['result'] : {},
        error: raw['error'] || '',
        answer: raw['answer'] || ''
      )
    end
  end

  # Options for chat. wait defaults to true matching the protocol.
  ChatOptions = Struct.new(:session_id, :agent, :wait, keyword_init: true) do
    def initialize(session_id: '', agent: '', wait: nil)
      super(session_id: session_id, agent: agent, wait: wait)
    end
  end

  # Normalized result of a chat call.
  ChatResult = Struct.new(:session_id, :task_id, :task, :answer, keyword_init: true)

  # Return task.result.answer or the top-level task answer.
  def self.extract_answer(task)
    answer = task&.result.is_a?(Hash) ? task.result['answer'] : nil
    return answer if answer.is_a?(String)

    task&.answer.to_s
  end

  # Production transport backed by the vendored LingoFuse Ruby binding.
  class LingoFuseTransport
    def initialize(options)
      @options = options
      @closed = false
      begin
        require_relative '../lingofuse'
        LingoFuse::Framework.set_option('Quiet', 'True')
        LingoFuse::Framework.set_option('ConsoleOutput', 'False')
        LingoFuse::Framework.set_option('Wait_Connection_ReadyOk', 'True')
        LingoFuse::Framework.set_option('Overlap_Connection', 'True')
        LingoFuse::Framework.set_option('Wait_Connection_Timeout', options.timeout_ms.to_s)
        LingoFuse::Framework.reset_prepare
        ret = LingoFuse::Framework.prepare_client(options.endpoint, nil)
        if ret == -1
          raise APIError.new(
            "LF_PrepareClient returned -1 for endpoint #{options.endpoint}",
            code: 'CONNECT_FAILED'
          )
        end
        ready = LingoFuse::Framework.prepare_done
        unless ready == true || ready == 1
          raise APIError.new(
            "failed to connect to #{options.endpoint} (return code #{ready.inspect})",
            code: 'CONNECT_FAILED'
          )
        end
        @app_name = options.app_name
      rescue APIError
        raise
      rescue StandardError => e
        raise APIError.new(
          "failed to connect to #{options.endpoint}: #{e.message}",
          code: 'CONNECT_FAILED'
        )
      end
    end

    def call(api_name, payload, timeout_ms)
      param = nil
      result = nil
      begin
        param = LingoFuse::DataHandle.new(api_name)
        LingoFuse::LfIo.write_json(param, payload)
        result = LingoFuse::Framework.call(@app_name, param, timeout_ms)
        bytes = LingoFuse::LfIo.read_string_bytes(result)
        if bytes.nil? || bytes.empty?
          raise APIError.new('API timed out or target unreachable',
                             api: api_name, code: 'CALL_TIMEOUT')
        end
        begin
          raw = JSON.parse(bytes)
        rescue JSON::ParserError => e
          raise APIError.new("invalid JSON response: #{e.message}",
                             api: api_name, code: 'INVALID_RESPONSE')
        end
        unless raw.is_a?(Hash)
          raise APIError.new('API returned a non-object JSON value',
                             api: api_name, code: 'INVALID_RESPONSE')
        end
        raw
      rescue APIError
        raise
      rescue StandardError => e
        raise APIError.new(e.message, api: api_name, code: 'CALL_FAILED')
      ensure
        begin
          result&.dispose
        rescue StandardError
          nil
        end
        begin
          param&.dispose
        rescue StandardError
          nil
        end
      end
    end

    def close
      return if @closed

      @closed = true
      begin
        LingoFuse::Framework.exit_main_thread
      rescue StandardError
        nil
      end
      begin
        LingoFuse::Framework.shutdown
      rescue StandardError
        nil
      end
    end
  end

  # Z-AgentHub protocol client over LingoFuse JSON Call.
  class Client
    def initialize(options = nil, transport: nil)
      @options = ZAgentHub.normalize_options(options)
      @transport = transport
      @lock = Mutex.new
    end

    def self.default
      new
    end

    attr_reader :options

    def connect
      @lock.synchronize do
        return nil unless @transport.nil?

        @transport = LingoFuseTransport.new(@options)
      end
      nil
    end

    def close
      transport = @lock.synchronize do
        current = @transport
        @transport = nil
        current
      end
      begin
        transport&.close
      rescue StandardError
        nil
      end
      nil
    end

    def call_raw(api_name, payload = nil)
      api = api_name.to_s.strip
      if api.empty?
        raise APIError.new('api name must not be empty', code: 'INVALID_ARGUMENT')
      end

      transport = @lock.synchronize do
        @transport ||= LingoFuseTransport.new(@options)
      end
      request = {}
      (payload || {}).each do |key, value|
        request[key.to_s] = value
      end
      if !@options.token.empty? && !request.key?('token')
        request['token'] = @options.token
      end
      raw = transport.call(api, request, @options.timeout_ms)
      unless raw.is_a?(Hash)
        raise APIError.new('API returned a non-object JSON value',
                           api: api, code: 'INVALID_RESPONSE')
      end
      raw
    end

    def service_info
      raw = call_raw('service_info')
      if raw['ok'] == false
        raise APIError.new(
          raw['error'].to_s.empty? ? 'service_info failed' : raw['error'].to_s,
          api: 'service_info', code: 'API_ERROR', status: raw['status'].to_i,
          payload: raw
        )
      end
      raw
    end

    def health
      request_data('health')
    end

    def manifest
      request_data('manifest')
    end

    def tools
      request_data('tools')
    end

    def create_session(title = '', agent = 'default')
      agent_name = agent.to_s.strip
      agent_name = 'default' if agent_name.empty?
      data = request_data('create_session', { 'title' => title.to_s, 'agent' => agent_name })
      session = decode_session(data['session'], 'create_session')
      if session.id.strip.empty?
        raise APIError.new('session id is empty', api: 'create_session',
                                                       code: 'INVALID_RESPONSE')
      end
      session
    end

    def list_sessions(limit = 0)
      payload = {}
      payload['limit'] = limit.to_i if limit.to_i.positive?
      data = request_data('list_sessions', payload)
      raw_sessions = data['sessions']
      sessions = raw_sessions.is_a?(Array) ? raw_sessions.select { |x| x.is_a?(Hash) }.map { |x| Session.from_hash(x) } : []
      count = data['count'].to_i
      count = sessions.length if count.zero?
      SessionList.new(sessions: sessions, count: count)
    end

    def get_session(session_id)
      data = request_data('get_session', { 'session_id' => session_id.to_s })
      session = decode_session(data['session'], 'get_session')
      if session.id.strip.empty?
        raise APIError.new('session id is empty', api: 'get_session',
                                                       code: 'INVALID_RESPONSE')
      end
      session
    end

    def delete_session(session_id)
      request_data('delete_session', { 'session_id' => session_id.to_s })
      nil
    end

    def chat(message, options = nil)
      opts = options || ChatOptions.new
      wait = opts.wait.nil? ? true : !!opts.wait
      payload = { 'message' => message.to_s, 'wait' => wait }
      payload['session_id'] = opts.session_id unless opts.session_id.to_s.strip.empty?
      payload['agent'] = opts.agent unless opts.agent.to_s.strip.empty?
      data = request_data('chat', payload)
      task = data['task'].is_a?(Hash) ? Task.from_hash(data['task']) : Task.new
      task_id = (data['task_id'] || task.id).to_s
      if task_id.empty?
        raise APIError.new('chat returned no task id', api: 'chat',
                                                         code: 'INVALID_RESPONSE')
      end
      task.id = task_id if task.id.empty?
      ChatResult.new(
        session_id: data['session_id'].to_s,
        task_id: task_id,
        task: task,
        answer: ZAgentHub.extract_answer(task)
      )
    end

    private

    def request_data(api_name, payload = nil)
      raw = call_raw(api_name, payload)
      unless raw.key?('ok') && [true, false].include?(raw['ok'])
        raise APIError.new('response is missing the ok field', api: api_name,
                                                                 code: 'INVALID_RESPONSE',
                                                                 payload: raw)
      end
      unless raw['ok']
        message = raw['error'].to_s
        message = "API #{api_name} failed" if message.empty?
        raise APIError.new(message, api: api_name, code: 'API_ERROR',
                                    status: raw['status'].to_i, payload: raw)
      end
      data = raw['data']
      return {} if data.nil?
      unless data.is_a?(Hash)
        raise APIError.new('data field is not a JSON object', api: api_name,
                                                                 code: 'INVALID_RESPONSE',
                                                                 payload: raw)
      end
      data
    end

    def decode_session(raw, api_name)
      unless raw.is_a?(Hash)
        raise APIError.new('response contains no session', api: api_name,
                                                             code: 'INVALID_RESPONSE')
      end
      Session.from_hash(raw)
    end
  end
end
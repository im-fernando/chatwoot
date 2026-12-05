class Api::V1::Accounts::InboxesController < Api::V1::Accounts::BaseController
  include Api::V1::InboxesHelper
  before_action :fetch_inbox, except: [:index, :create]
  before_action :fetch_agent_bot, only: [:set_agent_bot]
  # we are already handling the authorization in fetch inbox
  before_action :check_authorization, except: [:show, :evolution_connect, :evolution_connection_status]

  include Api::V1::Accounts::Concerns::WhatsappHealthManagement

  def index
    @inboxes = policy_scope(Current.account.inboxes)
               .includes(:channel, :portal, :working_hours, { avatar_attachment: :blob })
               .order_by_name
  end

  def show; end

  # Deprecated: This API will be removed in 2.7.0
  def assignable_agents
    @assignable_agents = @inbox.assignable_agents
  end

  def campaigns
    @campaigns = @inbox.campaigns
  end

  def avatar
    @inbox.avatar.attachment.destroy! if @inbox.avatar.attached?
    head :ok
  end

  def create
    ActiveRecord::Base.transaction do
      channel = create_channel
      @inbox = Current.account.inboxes.build(
        {
          name: inbox_name(channel),
          channel: channel
        }.merge(
          permitted_params.except(:channel)
        )
      )
      @inbox.save!
    end
  rescue Whatsapp::EvolutionProvisioningService::ProvisioningError => e
    render json: { message: e.message }, status: :unprocessable_content
  rescue ActiveRecord::RecordInvalid => e
    render json: {
      message: e.record.errors.full_messages.join(', '),
      attributes: e.record.errors.attribute_names
    }, status: :unprocessable_content
  end

  def evolution_connect
    return unless ensure_evolution_whatsapp_channel!

    channel = @inbox.channel
    base = evolution_channel_base_url(channel)
    instance = CGI.escape(channel.provider_config['evolution_instance'].to_s)
    response = HTTParty.get(
      "#{base}/instance/connect/#{instance}",
      headers: channel.api_headers,
      timeout: 45
    )

    render json: { status: response.code, data: response.parsed_response }
  end

  def evolution_connection_status
    return unless ensure_evolution_whatsapp_channel!

    channel = @inbox.channel
    base = evolution_channel_base_url(channel)
    instance = CGI.escape(channel.provider_config['evolution_instance'].to_s)
    response = HTTParty.get(
      "#{base}/instance/connectionState/#{instance}",
      headers: channel.api_headers,
      timeout: 20
    )

    state = response.parsed_response.dig('instance', 'state')
    render json: { status: response.code, connection_state: state }
  end

  def update
    continue_update = false

    ActiveRecord::Base.transaction do
      continue_update = update_branded_email_layout
      raise ActiveRecord::Rollback unless continue_update

      inbox_params = permitted_params.except(:channel, :csat_config)
      inbox_params[:csat_config] = format_csat_config(permitted_params[:csat_config]) if permitted_params[:csat_config].present?
      inbox_params[:menu_triage_config] = permitted_params[:menu_triage_config].to_h if permitted_params.key?(:menu_triage_config)
      @inbox.update!(inbox_params)
      update_inbox_working_hours
      update_channel if channel_update_required?
    end

    return unless continue_update
  end

  def agent_bot
    @agent_bot = @inbox.agent_bot
  end

  def set_agent_bot
    if @agent_bot
      agent_bot_inbox = @inbox.agent_bot_inbox || AgentBotInbox.new(inbox: @inbox)
      agent_bot_inbox.agent_bot = @agent_bot
      agent_bot_inbox.save!
    elsif @inbox.agent_bot_inbox.present?
      @inbox.agent_bot_inbox.destroy!
    end
    head :ok
  end

  def reset_secret
    return head :not_found unless @inbox.api?

    @inbox.channel.reset_secret!
  end

  def destroy
    ::DeleteObjectJob.perform_later(@inbox, Current.user, request.ip) if @inbox.present?
    render status: :ok, json: { message: I18n.t('messages.inbox_deletetion_response') }
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:id])
    authorize @inbox, :show?
  end

  def fetch_agent_bot
    @agent_bot = AgentBot.accessible_to(Current.account).find(params[:agent_bot]) if params[:agent_bot]
  end

  def create_channel
    channel_root = permitted_params[:channel]
    return if channel_root.blank?
    return unless allowed_channel_types.include?(channel_root[:type])

    if evolution_auto_provision?
      ch = whatsapp_channel_params || {}
      return Whatsapp::EvolutionProvisioningService.new(
        account: Current.account,
        inbox_name: permitted_params[:name],
        api_base_url: ch.dig(:provider_config, :api_base_url),
        phone_number: ch[:phone_number]
      ).create_channel!
    end

    account_channels_method.create!(permitted_params(channel_type_from_params::EDITABLE_ATTRS)[:channel].except(:type))
  end

  def evolution_auto_provision?
    ch = whatsapp_channel_params
    return false if ch.blank?

    return false unless ch[:type].to_s == 'whatsapp' && ch[:provider].to_s == 'evolution_api'

    ActiveModel::Type::Boolean.new.cast(ch.dig(:provider_config, :auto_provision))
  end

  def whatsapp_channel_params
    permitted_params(Channel::Whatsapp::EDITABLE_ATTRS)[:channel]
  end

  def ensure_evolution_whatsapp_channel!
    channel = @inbox.channel
    if channel.is_a?(Channel::Whatsapp) && channel.provider == 'evolution_api'
      return true
    end

    render json: { message: 'Not an unofficial WhatsApp inbox' }, status: :bad_request
    false
  end

  def evolution_channel_base_url(channel)
    channel.provider_config['api_base_url'].presence || ENV.fetch('EVOLUTION_API_BASE_URL', 'http://localhost:8080').to_s.sub(%r{/$}, '')
  end

  def allowed_channel_types
    %w[web_widget api email line telegram whatsapp sms]
  end

  def update_inbox_working_hours
    @inbox.update_working_hours(params.permit(working_hours: Inbox::OFFISABLE_ATTRS)[:working_hours]) if params[:working_hours]
  end

  def update_channel
    channel_attributes = get_channel_attributes(@inbox.channel_type)
    return if permitted_params(channel_attributes)[:channel].blank?

    validate_and_update_email_channel(channel_attributes) if @inbox.inbox_type == 'Email'

    reauthorize_and_update_channel(channel_attributes)
    update_channel_feature_flags
  end

  def channel_update_required?
    permitted_params(get_channel_attributes(@inbox.channel_type))[:channel].present?
  end

  def validate_and_update_email_channel(channel_attributes)
    validate_email_channel(channel_attributes)
  rescue StandardError => e
    render json: { message: e }, status: :unprocessable_content and return
  end

  def reauthorize_and_update_channel(channel_attributes)
    @inbox.channel.update!(permitted_params(channel_attributes)[:channel])
    @inbox.channel.reauthorized! if @inbox.channel.respond_to?(:reauthorized!)
  end

  def update_channel_feature_flags
    return unless @inbox.web_widget?
    return unless permitted_params(Channel::WebWidget::EDITABLE_ATTRS)[:channel].key? :selected_feature_flags

    @inbox.channel.selected_feature_flags = permitted_params(Channel::WebWidget::EDITABLE_ATTRS)[:channel][:selected_feature_flags]
    @inbox.channel.save!
  end

  def format_csat_config(config)
    formatted = {
      'display_type' => config['display_type'] || 'emoji',
      'message' => config['message'] || '',
      'text_flow_enabled' => config['text_flow_enabled'] || false,
      :survey_rules => {
        'operator' => config.dig('survey_rules', 'operator') || 'contains',
        'values' => config.dig('survey_rules', 'values') || []
      },
      'button_text' => config['button_text'] || 'Please rate us',
      'language' => config['language'] || 'en'
    }
    format_template_config(config, formatted)
    formatted
  end

  def format_template_config(config, formatted)
    formatted['template'] = config['template'] if config['template'].present?
  end

  def update_branded_email_layout
    return true unless params.key?(:branded_email_layout)

    branded_email_layout = normalized_branded_email_layout

    unless Current.account.feature_enabled?(:branded_email_templates)
      return true if branded_email_layout.blank?

      render_could_not_create_error('Branded email templates feature is not enabled')
      return false
    end

    unless @inbox.email?
      return true if branded_email_layout.blank?

      render_could_not_create_error('Branded email layout is only supported for email inboxes')
      return false
    end

    @inbox.update_branded_email_layout!(branded_email_layout)
    true
  rescue ActiveRecord::RecordInvalid => e
    render_could_not_create_error(e.record.errors.full_messages.join(', '))
    false
  end

  def normalized_branded_email_layout = params[:branded_email_layout] == 'null' ? nil : params[:branded_email_layout]

  def inbox_attributes
    [:name, :avatar, :greeting_enabled, :greeting_message, :enable_email_collect, :csat_survey_enabled,
     :enable_auto_assignment, :working_hours_enabled, :out_of_office_message, :timezone, :allow_messages_after_resolved,
     :lock_to_single_conversation, :portal_id, :sender_name_type, :business_name,
     { csat_config: [:display_type, :message, :button_text, :language, :text_flow_enabled,
                     { survey_rules: [:operator, { values: [] }],
                       template: [:name, :template_id, :friendly_name, :content_sid, :approval_sid, :created_at, :language, :status] }] },
     { menu_triage_config: [:enabled, :menu_message, :invalid_message, :confirmation_message,
                            { schedules: [:id, :name, { days: [:start, :end] }],
                              options: [:label, :team_id, :conversation_label, { schedule_ids: [] }] }] }]
  end

  def permitted_params(channel_attributes = [])
    # We will remove this line after fixing https://linear.app/chatwoot/issue/CW-1567/null-value-passed-as-null-string-to-backend
    params.each { |k, v| params[k] = params[k] == 'null' ? nil : v }
    params.permit(*inbox_attributes, channel: [:type, *channel_attributes])
  end

  def channel_type_from_params
    type = permitted_params[:channel]&.[](:type)
    {
      'web_widget' => Channel::WebWidget,
      'api' => Channel::Api,
      'email' => Channel::Email,
      'line' => Channel::Line,
      'telegram' => Channel::Telegram,
      'whatsapp' => Channel::Whatsapp,
      'sms' => Channel::Sms
    }[type]
  end

  def get_channel_attributes(channel_type)
    channel_type.constantize.const_defined?(:EDITABLE_ATTRS) ? channel_type.constantize::EDITABLE_ATTRS.presence : []
  end
end

Api::V1::Accounts::InboxesController.prepend_mod_with('Api::V1::Accounts::InboxesController')

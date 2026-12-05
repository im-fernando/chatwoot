# Sector menu for WhatsApp inboxes: new conversations start as pending, the contact picks a
# sector by number or name and the conversation opens with that sector's team and/or label. Configured per inbox in `menu_triage_config`:
#   { 'enabled' => true, 'menu_message' => '...', 'invalid_message' => '...', 'confirmation_message' => '...',
#     'schedules' => [{ 'id' => 'abc', 'name' => 'Comercial', 'days' => { '1' => { 'start' => '07:00', 'end' => '18:00' } } }],
#     'options' => [{ 'label' => 'PDV', 'team_id' => 1, 'conversation_label' => 'pdv', 'schedule_id' => 'abc' }] }
# `team_id`, `conversation_label` and `schedule_id` are optional: a sector may only tag the conversation, only route it, or both.
class Whatsapp::MenuTriageService
  STATE_KEY = 'menu_triage'.freeze
  # Customers often send several messages in a row (audio + "oi" + ...). Within this window after
  # the menu went out, non-numeric messages are left alone instead of answered with "invalid option".
  BURST_WINDOW = 1.minute
  CHOICE_PATTERN = /\A(?:op[cç][aã]o\s*)?(\d{1,2})[\s.)\-]*\z/i
  NAME_REPLY_MAX_WORDS = 6
  NAME_STOPWORDS = %w[dos das que com para por setor].freeze

  pattr_initialize [:conversation!, :message!]

  def self.enabled_for?(inbox)
    config = inbox.menu_triage_config
    inbox.whatsapp? && config['enabled'] == true && config['options'].present?
  end

  def perform
    return unless message.incoming? && self.class.enabled_for?(inbox)

    # A conversation created in this same request still has the DB-generated display_id as an
    # unpersisted change, and with_lock refuses dirty records, so reload it first.
    conversation.reload.with_lock do
      next unless conversation.pending? && state['status'] != 'completed'

      I18n.with_locale(account.locale) { handle_message }
    end
  end

  private

  delegate :inbox, :account, to: :conversation

  def handle_message
    option = selected_option
    if option.nil?
      reply_to_unknown_input
    elsif available?(option)
      route_to(option)
    else
      send_reply("#{I18n.t('conversations.menu_triage.unavailable', label: option['label'], reopening: reopening_text(option))}\n\n#{options_text}")
      mark_awaiting_choice
    end
  end

  def reply_to_unknown_input
    if state['status'] == 'awaiting_choice'
      return if within_burst_window? && !numeric_input?

      send_reply("#{config['invalid_message'].presence || I18n.t('conversations.menu_triage.invalid')}\n\n#{options_text}")
    else
      send_reply("#{config['menu_message'].presence || I18n.t('conversations.menu_triage.menu')}\n\n#{options_text}")
    end
    mark_awaiting_choice
  end

  def selected_option
    text = message.content.to_s.strip
    return if text.blank?

    number = text[CHOICE_PATTERN, 1]
    return options[number.to_i - 1] if number && number.to_i.between?(1, options.size)

    option_by_name(text)
  end

  # Customers often type the sector name instead of its number ("pdv", "é o fiscal"). Short replies
  # are matched against the words of each label; the option sharing the most words wins, and a tie
  # (e.g. a word present in two labels) counts as no choice so the menu is shown again.
  def option_by_name(text)
    words = name_words(text)
    return if words.empty? || words.size > NAME_REPLY_MAX_WORDS

    scores = options.map { |option| (name_words(option['label']) & words).size }
    best = scores.max
    return if best.zero? || scores.count(best) > 1

    options[scores.index(best)]
  end

  def name_words(text)
    I18n.transliterate(text.to_s.downcase).scan(/[a-z0-9]+/).select { |word| word.length >= 3 } - NAME_STOPWORDS
  end

  def numeric_input?
    message.content.to_s.strip.match?(CHOICE_PATTERN)
  end

  def within_burst_window?
    state['prompted_at'].present? && Time.zone.parse(state['prompted_at']) > BURST_WINDOW.ago
  end

  def route_to(option)
    team = account.teams.find_by(id: option['team_id'])
    conversation.update!(
      status: :open,
      team: team,
      additional_attributes: conversation.additional_attributes.merge(STATE_KEY => { 'status' => 'completed', 'sector' => option['label'] })
    )
    conversation.add_labels(option['conversation_label'])
    send_confirmation(option)
    send_media_note
  end

  def send_confirmation(option)
    template = config['confirmation_message']
    return if template.blank?

    send_reply(template.gsub('{{protocolo}}', protocol).gsub('{{setor}}', option['label'].to_s))
  end

  # The bot only shows the menu, so whatever the customer sent before choosing (usually an audio
  # explaining the problem) stays above it in the conversation. This note points the agent to it.
  def send_media_note
    media_count = Attachment.where(message: conversation.messages.incoming.where.not(id: message.id)).distinct.count(:message_id)
    return if media_count.zero?

    Messages::MessageBuilder.new(nil, conversation, { content: I18n.t('conversations.menu_triage.media_note', count: media_count),
                                                      private: true }).perform
  end

  def options_text
    options.each_with_index.map do |option, index|
      line = "#{index + 1} — #{option['label']}"
      available?(option) ? line : "#{line} #{I18n.t('conversations.menu_triage.closed_now')}"
    end.join("\n")
  end

  # A sector follows one named schedule (`schedule_id`); no schedule means 24/7.
  # Each schedule's `days` maps weekday ("0" = Sunday) to { 'start', 'end' } in "HH:MM" (inbox timezone);
  # missing days are closed. Blank or equal times mean the whole day, and an end before the start runs
  # past midnight into the next day (e.g. 07:00 to 00:00, 22:00 to 06:00).
  def available?(option)
    schedule = schedule_for(option)
    return true if schedule.nil?

    now = Time.current.in_time_zone(inbox.timezone)
    time = now.strftime('%H:%M')
    days = schedule['days'] || {}
    open_today?(days[now.wday.to_s], time) || open_since_yesterday?(days[((now.wday - 1) % 7).to_s], time)
  end

  def schedule_for(option)
    Array(config['schedules']).find { |schedule| schedule['id'] == option['schedule_id'] }
  end

  def open_today?(hours, time)
    return false if hours.nil?
    return true if all_day?(hours)
    return time >= hours['start'] && time < hours['end'] if hours['start'] < hours['end']

    time >= hours['start']
  end

  def open_since_yesterday?(hours, time)
    return false if hours.nil? || all_day?(hours)

    hours['start'] > hours['end'] && time < hours['end']
  end

  def all_day?(hours)
    hours['start'].blank? || hours['end'].blank? || hours['start'] == hours['end']
  end

  # The menu only flags closed sectors; when one is picked anyway the contact is told when it opens
  # next ("abre hoje às 13:00", "abre amanhã às 07:00", "abre segunda às 07:00"), not the whole week.
  def reopening_text(option)
    days = schedule_for(option)['days'] || {}
    now = Time.current.in_time_zone(inbox.timezone)
    (0..7).each do |offset|
      weekday = (now.wday + offset) % 7
      hours = days[weekday.to_s]
      next if hours.nil?

      start = all_day?(hours) ? '00:00' : hours['start']
      next if offset.zero? && start <= now.strftime('%H:%M')

      return reopening_phrase(offset, weekday, start)
    end
  end

  def reopening_phrase(offset, weekday, start)
    case offset
    when 0 then I18n.t('conversations.menu_triage.reopens_today', time: start)
    when 1 then I18n.t('conversations.menu_triage.reopens_tomorrow', time: start)
    else I18n.t('conversations.menu_triage.reopens_on', day: I18n.t('conversations.menu_triage.day_names')[weekday], time: start)
    end
  end

  def protocol
    "##{conversation.display_id.to_s.rjust(4, '0')}"
  end

  def mark_awaiting_choice
    conversation.update!(
      additional_attributes: conversation.additional_attributes.merge(
        STATE_KEY => { 'status' => 'awaiting_choice', 'prompted_at' => Time.current.iso8601 }
      )
    )
  end

  def send_reply(text)
    Messages::MessageBuilder.new(nil, conversation, { content: text, private: false }).perform
  end

  def state
    conversation.additional_attributes[STATE_KEY] || {}
  end

  def config
    inbox.menu_triage_config
  end

  def options
    config['options']
  end
end

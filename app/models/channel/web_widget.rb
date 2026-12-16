# == Schema Information
#
# Table name: channel_web_widgets
#
#  id                    :integer          not null, primary key
#  allowed_domains       :text             default("")
#  bubble_position       :string           default("right"), not null
#  bubble_type           :string           default("standard"), not null
#  continuity_via_email  :boolean          default(TRUE), not null
#  feature_flags         :integer          default(7), not null
#  hmac_mandatory        :boolean          default(FALSE)
#  hmac_token            :string
#  launcher_title        :string           default(""), not null
#  pre_chat_form_enabled :boolean          default(FALSE)
#  pre_chat_form_options :jsonb
#  reply_time            :integer          default("in_a_few_minutes")
#  site_aviso_no_ar_em   :datetime
#  site_bubble_in_code   :boolean
#  site_last_seen_at     :datetime
#  site_last_seen_origin :string
#  website_token         :string
#  website_url           :string
#  welcome_tagline       :string
#  welcome_title         :string
#  widget_color          :string           default("#1f93ff")
#  created_at            :datetime         not null
#  updated_at            :datetime         not null
#  account_id            :integer
#
# Indexes
#
#  index_channel_web_widgets_on_hmac_token     (hmac_token) UNIQUE
#  index_channel_web_widgets_on_website_token  (website_token) UNIQUE
#

class Channel::WebWidget < ApplicationRecord
  include Channelable
  include FlagShihTzu

  self.table_name = 'channel_web_widgets'
  EDITABLE_ATTRS = [:website_url, :widget_color, :welcome_title, :welcome_tagline, :reply_time, :pre_chat_form_enabled,
                    :continuity_via_email, :hmac_mandatory, :allowed_domains, :bubble_position, :bubble_type, :launcher_title,
                    { pre_chat_form_options: [:pre_chat_message, :require_email,
                                              { pre_chat_fields:
                                                [:field_type, :label, :placeholder, :name, :enabled, :type, :enabled, :required,
                                                 :locale, { values: [] }, :regex_pattern, :regex_cue] }] },
                    { selected_feature_flags: [] }].freeze

  before_validation :validate_pre_chat_options
  validates :website_url, presence: true
  validates :widget_color, presence: true
  # #3753 — o botão do chat no site: os mesmos valores que o SDK entende (`window.chatwootSettings`).
  BUBBLE_POSITIONS = %w[left right].freeze
  BUBBLE_TYPES = %w[standard expanded_bubble].freeze
  LAUNCHER_TITLE_MAX_LENGTH = 40
  normalizes :launcher_title, with: ->(titulo) { titulo.to_s.strip }, apply_to_nil: true
  validates :bubble_position, inclusion: { in: BUBBLE_POSITIONS }
  validates :bubble_type, inclusion: { in: BUBBLE_TYPES }
  validates :launcher_title, length: { maximum: LAUNCHER_TITLE_MAX_LENGTH }
  has_many :portals, foreign_key: 'channel_web_widget_id', dependent: :nullify, inverse_of: :channel_web_widget
  # #3931 — o aviso "o chat está no ar" tem o canal como ator: sem o canal, ele não tem o que abrir, e a lista de avisos da
  # pessoa dá erro. Apagados depois do canal, na mesma transação, e não antes (`dependent:`): o DELETE do canal espera o
  # Widget::AvisoDeChatNoAr que esteja no meio, e só então os avisos dele aparecem para serem apagados.
  has_many :notifications, as: :primary_actor # rubocop:disable Rails/HasManyOrHasOneDependent
  after_destroy { Notification.where(primary_actor_type: self.class.polymorphic_name, primary_actor_id: id).delete_all }

  has_secure_token :website_token
  has_secure_token :hmac_token

  has_flags 1 => :attachments,
            2 => :emoji_picker,
            3 => :end_conversation,
            4 => :use_inbox_avatar_for_bot,
            5 => :allow_mobile_webview,
            :column => 'feature_flags',
            :check_for_column => false

  enum :reply_time, { in_a_few_minutes: 0, in_a_few_hours: 1, in_a_day: 2 }

  def name
    'Website'
  end

  # O que o aviso do sino precisa para abrir o canal (#3931).
  def push_event_data
    { id: id, inbox_id: inbox&.id }
  end

  def web_widget_script
    "
    <script>
      (function(d,t) {
        var BASE_URL=\"#{ENV.fetch('FRONTEND_URL', '')}\";
        var g=d.createElement(t),s=d.getElementsByTagName(t)[0];
        g.src=BASE_URL+\"/packs/js/sdk.js\";
        g.async = true;
        s.parentNode.insertBefore(g,s);
        g.onload=function(){
          window.chatwootSDK.run({
            websiteToken: '#{website_token}',
            baseUrl: BASE_URL
          })
        }
      })(document,\"script\");
    </script>
    "
  end

  def validate_pre_chat_options
    return if pre_chat_form_options.with_indifferent_access['pre_chat_fields'].present?

    self.pre_chat_form_options = {
      pre_chat_message: 'Share your queries or comments here.',
      pre_chat_fields: [
        {
          'field_type': 'standard', 'label': 'Email Id', 'name': 'emailAddress', 'type': 'email', 'required': true, 'enabled': false
        },
        {
          'field_type': 'standard', 'label': 'Full name', 'name': 'fullName', 'type': 'text', 'required': false, 'enabled': false
        },
        {
          'field_type': 'standard', 'label': 'Phone number', 'name': 'phoneNumber', 'type': 'text', 'required': false, 'enabled': false
        }
      ]
    }
  end

  def create_contact_inbox(additional_attributes = {})
    ::ContactInboxWithContactBuilder.new({
                                           inbox: inbox,
                                           contact_attributes: { additional_attributes: additional_attributes }
                                         }).perform
  end
end

# IA cuida dos comentários (#2212): o cuidado de um post (Instagram ou Página do Facebook) ou de um anúncio (as duas
# redes). Guarda o que a pessoa aprovou na tela: a ficha do que o post oferece, a correção dela, a mensagem do privado,
# para quem ele vai (`para_quem`, nas palavras do dono: a IA decide comentário a comentário se é o caso), o botão do
# link, as frases públicas, a resposta do preço (nil: a chave do preço desligada) e quem continua a conversa quando
# a pessoa responde. Os textos ficam como a tela mostrou, no idioma de quem aprovou: o servidor não
# monta frase.
#
# #2458 (a IA escreve as respostas): `temas` são os chips marcados no passo 2 (os chips somam), pela chave estável de
# cada um (TEMAS), nunca pelo texto no idioma de quem salvou; o `para_quem` segue sendo a frase que a tela mostra com
# eles. `assunto_proibido` é sobre o que a IA não fala, e `tom` o
# pedido de tom para as respostas escritas pela IA.
#
# #3306: `modes` diz onde a IA responde ('comment': no próprio comentário; 'private': no privado), e `agent` é quem o dono
# escolheu para responder neste post ou anúncio (nil: o agente que atende a caixa, ComentariosIa::Porta). A mensagem e as
# frases públicas são do privado: quem só responde no comentário não precisa delas. Como o privado chega (direto, com
# convite para seguir ou só para quem segue), com o link e o arquivo, está em Crm::EntregaDoPrivado.
#
# #4010 (vender na conversa): `sells_text` é o que a dona vende, como escreveu; `sells_excerpts`, os trechos de preço e de
# link desse texto, copiados letra por letra; `selling_since`, vendendo desde quando (nil: não vende).
#
# O comentário não fica aqui (dado de terceiro, lido ao vivo); o que a IA fez com cada um fica nas ações do #2196.
class Crm::MetaAdsCommentCare < ApplicationRecord
  self.table_name = 'crm_meta_ads_comment_cares'

  TARGET_KINDS = %w[post ad].freeze
  NETWORKS = %w[instagram facebook both].freeze
  STATUSES = %w[on paused].freeze
  # assignment: você ou sua equipe, pela Atribuição; agent: o agente de IA da caixa.
  HANDOFFS = %w[assignment agent].freeze
  # Texto de uma mensagem do Instagram (a mais curta das duas redes), em bytes UTF-8, como a Meta conta: acento e emoji
  # ocupam mais de um byte. É a régua de todo privado do Instagram, da IA e da pessoa (InstagramPrivateReply.valid_text!,
  # #2543); a tela conta igual (dashboard/helper/privadoDoInstagram.js).
  MESSAGE_LIMIT = 1_000
  NOTE_LIMIT = 500
  PHRASES = (1..3)
  PHRASE_LIMIT = 300
  # Os chips do passo 2 (#2458): perguntar o preço, pedir o link, pedir o catálogo, pedir o que o post oferece (#3306).
  TEMAS = %w[price link catalog offer].freeze
  NO_COMENTARIO = 'comment'.freeze
  NO_PRIVADO = 'private'.freeze
  MODES = [NO_COMENTARIO, NO_PRIVADO].freeze
  # O assunto proibido e o tom: uma frase cada.
  FRASE_DO_DONO_LIMIT = 300
  # O que a dona vende, e os dois tipos de trecho que saem dele sem mudar uma letra.
  SELLS_TEXT_LIMIT = 2_000
  # broken_link: o endereço que não abre. Fica anotado para não ir a ninguém.
  EXCERPT_KINDS = %w[price link broken_link].freeze

  include Crm::EntregaDoPrivado

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :inbox, optional: true
  belongs_to :agent, class_name: 'Autonomia::Agents::Agent', optional: true, inverse_of: :cuidados_de_comentarios
  # #2487: o material só deste post ou anúncio. Sai com o cuidado, com os trechos e o arquivo (nunca fica solto).
  has_many :sources, class_name: 'Autonomia::Agents::Source', foreign_key: :care_id, inverse_of: :care, dependent: :destroy
  # #3306: a linha não tem mais nada pendurado: sai de uma vez.
  has_many :paths, class_name: 'Crm::MetaAdsCommentPath', foreign_key: :care_id, inverse_of: :care, dependent: :delete_all
  has_many :sales, class_name: 'Crm::MetaAdsCommentSale', foreign_key: :care_id, inverse_of: :care, dependent: :delete_all

  validates :target_kind, inclusion: { in: TARGET_KINDS }
  validates :target_id, presence: true, uniqueness: { scope: [:account_id, :target_kind] }
  validates :network, inclusion: { in: NETWORKS }
  validates :status, inclusion: { in: STATUSES }
  validates :handoff, inclusion: { in: HANDOFFS }
  validates :message, presence: true, if: :no_privado?
  validates :note, length: { maximum: NOTE_LIMIT }
  validates :para_quem, length: { maximum: NOTE_LIMIT }
  validates :price_reply, length: { maximum: PHRASE_LIMIT }
  validates :assunto_proibido, :tom, length: { maximum: FRASE_DO_DONO_LIMIT }
  validates :sells_text, length: { maximum: SELLS_TEXT_LIMIT }
  validates :sells_text, presence: true, if: :selling_since
  validate :trechos_do_texto
  validate :message_no_limite
  validate :phrases_validas
  validate :temas_validos
  validate :modes_validos
  validate :agente_pode_responder, if: :will_save_change_to_agent_id?

  scope :on, -> { where(status: 'on') }
  # #4010: ligado e vendendo na conversa.
  scope :vendendo, -> { on.where.not(selling_since: nil) }

  # O cuidado que vale para um comentário: o do anúncio, quando ele veio de um (pelo id do anúncio ou por um dos posts
  # do criativo), senão o do post. Só o da rede do comentário (ou das duas). Vários anúncios com o mesmo post: vale o
  # mais antigo (menor id) que está ligado, sempre o mesmo. O anúncio pausado só conta quando o comentário traz o id dele
  # (o Instagram traz): a IA não cuida (nil), e o cuidado do post não entra no lugar dele. Sem o id (o Facebook nunca
  # traz), o anúncio pausado não bloqueia: o post impulsionado é o mesmo do orgânico, e o cuidado do post vale (#2520).
  def self.cuidando(account_id:, network:, post_id:, ad_id:)
    escopo = where(account_id: account_id, network: [network.to_s, 'both']).order(:id)
    anuncio = do_anuncio(escopo, post_id, ad_id)
    return (anuncio if anuncio.status == 'on') if anuncio

    (post_id.present? && escopo.on.find_by(target_kind: 'post', target_id: post_id.to_s)) || nil
  end

  # Pelo id do anúncio, o dele (ligado ou não). Pelo post do criativo, só o ligado.
  def self.do_anuncio(escopo, post_id, ad_id)
    anuncios = escopo.where(target_kind: 'ad')
    pelo_id = ad_id.present? && anuncios.find_by(target_id: ad_id.to_s)
    return pelo_id if pelo_id
    return if post_id.blank?

    anuncios.on.find_by('post_ids @> ?', [post_id.to_s].to_json)
  end

  def no_comentario?
    Array(modes).include?(NO_COMENTARIO)
  end

  def no_privado?
    Array(modes).include?(NO_PRIVADO)
  end

  # Post sem produto: a IA só esconde propaganda e avisa reclamação.
  def offer?
    offer.to_h['offer'].present?
  end

  # A IA só manda privado se o dono quer (`modes`) e se ela sabe o que o post oferece ou para quem mandar. Sem isso, ela só
  # esconde propaganda e avisa reclamação.
  def privado?
    no_privado? && (offer? || para_quem.present?)
  end

  # O que a pessoa recebe no privado: só a mensagem do dono, como a tela mostra. Nada é acrescentado (decisão do Rodrigo
  # no teste real de 30/10: o aviso de mensagem automática saiu).
  def texto_do_privado
    message.to_s.strip
  end

  # A frase do comentário depois do privado. `vez` reveza as frases, para a IA não repetir a mesma em seguida.
  def resposta_publica(decisao, vez)
    return price_reply if decisao == 'price' && price_reply.present?

    phrases[vez % phrases.size]
  end

  private

  def message_no_limite
    errors.add(:message, :too_long) if texto_do_privado.bytesize > MESSAGE_LIMIT
  end

  # Sem o privado, as frases não são usadas: a lista pode vir vazia.
  def phrases_validas
    lista = Array(phrases)
    return if lista.empty? && !no_privado?

    valida = PHRASES.cover?(lista.size) && lista.all? { |frase| frase.is_a?(String) && frase.strip.length.between?(1, PHRASE_LIMIT) }
    errors.add(:phrases, :invalid) unless valida
  end

  def temas_validos
    lista = temas
    valida = lista.is_a?(Array) && lista.all? { |tema| TEMAS.include?(tema) } && lista.uniq.size == lista.size
    errors.add(:temas, :invalid) unless valida
  end

  def modes_validos
    valida = modes.is_a?(Array) && modes.any? && (modes - MODES).empty? && modes.uniq.size == modes.size
    errors.add(:modes, :invalid) unless valida
  end

  # [{ 'kind' => 'price', 'text' => 'R$ 97' }]: só vale trecho que está no texto da dona, igual.
  def trechos_do_texto
    errors.add(:sells_excerpts, :invalid) unless sells_excerpts.is_a?(Array) && sells_excerpts.all? { |trecho| trecho_da_dona?(trecho) }
  end

  def trecho_da_dona?(trecho)
    return false unless trecho.is_a?(Hash) && EXCERPT_KINDS.include?(trecho['kind'])

    texto = trecho['text']
    texto.is_a?(String) && texto.present? && sells_text.to_s.include?(texto)
  end

  # Só ao escolher: o agente que depois parou ou foi excluído não trava pausar nem editar o cuidado (a Porta diz que ele
  # não responde). Da conta do cuidado, que fale com cliente, e nunca a Lia.
  def agente_pode_responder
    return if agent_id.nil?

    errors.add(:agent, :invalid) unless agent && agent.account_id == account_id && agent.pode_responder_comentarios?
  end
end

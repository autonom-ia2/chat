# == Schema Information
#
# Table name: instagram_portas
#
#  id             :bigint           not null, primary key
#  antes          :jsonb
#  arroba         :string
#  chegadas_count :integer          default(0), not null
#  codigo         :string
#  erro_codigo    :string
#  estado         :string           default("rascunho"), not null
#  ligada         :boolean          default(FALSE), not null
#  mensagem       :text
#  perguntas      :jsonb            not null
#  publicada_em   :datetime
#  sugestao       :jsonb            not null
#  tentativas     :integer          default(0), not null
#  tipo           :string           not null
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  account_id     :bigint           not null
#  ad_id          :string
#  inbox_id       :bigint           not null
#
# Indexes
#
#  idx_instagram_portas_da_caixa         (inbox_id,tipo) UNIQUE WHERE (ad_id IS NULL)
#  idx_instagram_portas_do_anuncio       (account_id,ad_id) UNIQUE WHERE (ad_id IS NOT NULL)
#  index_instagram_portas_on_account_id  (account_id)
#  index_instagram_portas_on_codigo      (codigo) UNIQUE
#  index_instagram_portas_on_inbox_id    (inbox_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#

# Uma porta de entrada do Direct do Instagram (#4012): por onde a pessoa chega e o que ela encontra.
#
# - `perguntas`: até quatro perguntas prontas que aparecem para quem abre o Direct pela primeira vez. Uma linha por caixa.
# - `link`: o link do Direct (e o QR Code), reconhecido pelo `codigo`, com a mensagem de boas-vindas. Uma linha por caixa.
# - `anuncio`: a mensagem de boas-vindas de quem escreve por um anúncio (`ad_id`). Uma linha por anúncio.
#
# `ligada`: a mensagem de boas-vindas sai para quem chega (link e anúncio). `chegadas_count` conta quem chegou e escreveu ou
# tocou numa pergunta; só abrir o link não conta.
#
# Das perguntas: `perguntas` é o texto do dono; `sugestao`, o que a IA escreveu e ele ainda não aceitou; `antes`, a cópia
# do que estava no Instagram, como a Meta a devolve (Instagram::Portas::Grupos). `antes` nulo quer dizer que nunca foi lido,
# e lista vazia, que não havia nada: sem ler, não se publica. `estado`, `erro_codigo` e `tentativas` (as recusas seguidas)
# dizem em que pé está a publicação.
#
# Do link: `arroba` é o usuário que estava no link quando o dono o copiou, para avisar quando o @ mudar.
class Instagram::Porta < ApplicationRecord
  self.table_name = 'instagram_portas'

  TIPOS = %w[perguntas link anuncio].freeze
  # falhou: o Instagram não respondeu e tentamos de novo; recusada: respondeu que não aceita; mudou_fora: trocaram as
  # perguntas por outro lugar; retirada: o dono tirou do Instagram.
  ESTADOS = %w[rascunho publicando publicada falhou recusada mudou_fora retirada].freeze
  # A Meta aceita até quatro. O tamanho da pergunta ela não documenta: 80 é limite nosso.
  PERGUNTAS_LIMITE = 4
  PERGUNTA_LIMITE = 80
  MENSAGEM_LIMITE = 300
  # O começo diz que o código é nosso: a Meta entrega qualquer código que venha no link.
  PREFIXO_DO_CODIGO = 'c2y-'.freeze

  belongs_to :account
  belongs_to :inbox

  # Os índices únicos só deixam repetir o nulo, e é o `ad_id` nulo que separa as portas da caixa das do anúncio: vazio vira
  # nulo nos dois.
  normalizes :ad_id, :codigo, with: ->(valor) { valor.strip.presence }
  before_validation :gerar_codigo, on: :create, if: :link?

  validates :tipo, inclusion: { in: TIPOS }
  validates :tipo, uniqueness: { scope: :inbox_id }, unless: :anuncio?
  validates :estado, inclusion: { in: ESTADOS }
  validates :codigo, uniqueness: true, if: :link?
  validates :codigo, absence: true, unless: :link?
  validates :ad_id, presence: true, uniqueness: { scope: :account_id }, if: :anuncio?
  validates :ad_id, absence: true, unless: :anuncio?
  validates :mensagem, presence: true, if: :ligada?
  validates :mensagem, length: { maximum: MENSAGEM_LIMITE }
  validate :tipo_e_codigo_nao_mudam, on: :update
  validate :mensagem_cabe_no_instagram
  validate :perguntas_validas
  validate :caixa_do_instagram_da_conta

  def link?
    tipo == 'link'
  end

  def anuncio?
    tipo == 'anuncio'
  end

  private

  def gerar_codigo
    self.codigo = "#{PREFIXO_DO_CODIGO}#{SecureRandom.alphanumeric(16)}"
  end

  # O link já está na bio e o QR Code já foi impresso: trocar o código os deixaria sem dono. Uma porta também não vira outra.
  def tipo_e_codigo_nao_mudam
    errors.add(:codigo, :invalid) if codigo_changed?
    errors.add(:tipo, :invalid) if tipo_changed?
  end

  # O Instagram conta bytes: 300 emojis passam do limite dele.
  def mensagem_cabe_no_instagram
    errors.add(:mensagem, :invalid) if mensagem.to_s.bytesize > Crm::MetaAdsCommentCare::MESSAGE_LIMIT
  end

  # O limite de 80 é nosso: a pergunta que já estava no Instagram passa mesmo maior, para o dono poder ficar com a dele.
  def perguntas_validas
    aceitas = Array(perguntas_was) + [antes, antes_was].flat_map { |grupos| Instagram::Portas::Grupos.textos(grupos) }
    errors.add(:perguntas, :invalid) unless lista_de_perguntas?(perguntas, aceitas)
    errors.add(:sugestao, :invalid) unless lista_de_perguntas?(sugestao)
  end

  def lista_de_perguntas?(lista, aceitas = [])
    lista.is_a?(Array) && lista.size <= PERGUNTAS_LIMITE &&
      lista.all? { |pergunta| pergunta.is_a?(String) && pergunta.present? && (pergunta.length <= PERGUNTA_LIMITE || aceitas.include?(pergunta)) }
  end

  def caixa_do_instagram_da_conta
    return if inbox.nil?

    errors.add(:inbox, :invalid) unless inbox.account_id == account_id && inbox.channel_type == 'Channel::Instagram'
  end
end

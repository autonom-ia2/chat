# Cuidar dos comentários (#3306): como o privado chega a quem comentou, do jeito que o dono escolheu na tela.
#
# - `delivery`: 'direct' (entrega sem falar em seguir; é o do cuidado que já existia), 'invite' (entrega e convida a
#   seguir, sem exigir) ou 'followers' (só no Instagram: entrega depois de conferir que a pessoa segue,
#   ComentariosIa::Caminho). Seguir é sempre escolha do dono.
# - `invite_text`: o convite. `path_texts`: os textos e os nomes dos botões do caminho. Os dois como a tela mostrou, no
#   idioma de quem aprovou: o servidor não monta frase do dono.
# - `button`: { 'title', 'url' }, o link que vai num botão. `file`: um arquivo de qualquer tipo.
#
# A mensagem com botão da Meta aceita até BUTTON_TEXT_LIMIT letras: com arquivo, link ou convite, o texto inteiro cabe nela.
module Crm::EntregaDoPrivado
  extend ActiveSupport::Concern

  DIRETO = 'direct'.freeze
  CONVITE = 'invite'.freeze
  SO_SEGUIDOR = 'followers'.freeze
  DELIVERIES = [DIRETO, CONVITE, SO_SEGUIDOR].freeze
  BUTTON_TITLE_LIMIT = 20
  BUTTON_TEXT_LIMIT = 640
  URL_LIMIT = 2_000
  FILE_LIMIT = 40.megabytes
  TEXTOS_DO_CAMINHO = %w[opening ask not_yet].freeze
  BOTOES_DO_CAMINHO = %w[opening_button ask_button].freeze

  included do
    # Trocar ou tirar o arquivo não apaga o de antes: o botão "Abrir o arquivo" de quem já recebeu continua abrindo.
    has_one_attached :file, dependent: false

    validates :delivery, inclusion: { in: DELIVERIES }
    validates :invite_text, presence: true, if: -> { no_privado? && convite? }
    validate :botao_valido
    validate :caminho_valido
    validate :arquivo_no_limite
    validate :texto_cabe_com_botao
  end

  def convite?
    delivery == CONVITE
  end

  def so_seguidor?
    delivery == SO_SEGUIDOR
  end

  # O caminho de quem ainda não segue só existe no Instagram: no Facebook a Meta não diz quem segue, e a entrega é direta.
  def caminho_na?(network)
    so_seguidor? && network.to_s == 'instagram'
  end

  # O que a pessoa recebe primeiro no privado daquela rede: no caminho, a mensagem do botão.
  def primeiro_privado(network)
    caminho_na?(network) ? path_texts['opening'] : texto_do_privado
  end

  private

  def com_botao?
    convite? || button.present? || file.attached?
  end

  def botao_valido
    return if button.nil?

    titulo = button.to_h['title'].to_s.strip
    errors.add(:button, :invalid) unless titulo.length.between?(1, BUTTON_TITLE_LIMIT) && endereco?(button.to_h['url'].to_s)
  end

  def endereco?(url)
    return false if url.length > URL_LIMIT

    uri = URI.parse(url)
    uri.is_a?(URI::HTTP) && uri.host.to_s.include?('.')
  rescue URI::InvalidURIError
    false
  end

  def caminho_valido
    textos = path_texts.to_h
    return if textos.empty? && !so_seguidor?

    valido = TEXTOS_DO_CAMINHO.all? { |campo| textos[campo].to_s.strip.length.between?(1, BUTTON_TEXT_LIMIT) } &&
             BOTOES_DO_CAMINHO.all? { |campo| textos[campo].to_s.strip.length.between?(1, BUTTON_TITLE_LIMIT) }
    errors.add(:path_texts, :invalid) unless valido
  end

  def arquivo_no_limite
    errors.add(:file, :too_large) if file.attached? && file.blob.byte_size > FILE_LIMIT
  end

  def texto_cabe_com_botao
    return unless no_privado? && com_botao?

    inteiro = [texto_do_privado, (invite_text.to_s.strip if convite?)].compact_blank.join("\n\n")
    errors.add(:message, :too_long) if inteiro.length > BUTTON_TEXT_LIMIT
  end
end

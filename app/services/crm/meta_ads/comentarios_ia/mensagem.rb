# Cuidar dos comentários (#3306): o privado do dono como a Meta o recebe, com os botões, e como ele fica na conversa.
#
# O primeiro privado de um comentário é uma mensagem só. Por isso, quando a entrega é direta (convite ou sem falar em
# seguir), o arquivo vai num botão que o abre, seja qual for o tipo, junto do botão do link e do botão do perfil (só no
# convite, e só no Instagram). Sem botão nenhum e sem convite, sai o texto, como sempre foi.
#
# A mensagem com botões aceita até 640 letras. O que a IA escreveu e não cabe dá lugar à mensagem do dono, que o cuidado
# garante que cabe. Cada mensagem com botões tem a mesma coisa por extenso, com os endereços, para quando a Meta recusar os
# botões; se por extenso não couber, o convite sai antes do arquivo e do link.
class Crm::MetaAds::ComentariosIa::Mensagem
  LIMITE_COM_BOTAO = Crm::EntregaDoPrivado::BUTTON_TEXT_LIMIT
  LIMITE_DO_TEXTO = Crm::MetaAdsCommentCare::MESSAGE_LIMIT

  # Botões da Meta: { type: 'web_url', title:, url: } ou { type: 'postback', title:, payload: }.
  def self.com_botoes(texto, botoes)
    { attachment: { type: 'template', payload: { template_type: 'button', text: texto, buttons: botoes } } }
  end

  # Como a mensagem fica na conversa: o texto e, embaixo, cada botão (o de endereço abre).
  def self.na_conversa(texto, botoes)
    linhas = botoes.map { |botao| botao[:url] ? "[#{botao[:title]}](#{botao[:url]})" : "[#{botao[:title]}]" }
    [texto, linhas.join("\n")].compact_blank.join("\n\n")
  end

  # Os endereços dos botões por extenso; nil quando não cabe num texto do Direct.
  def self.por_extenso(texto, botoes)
    linhas = botoes.map { |botao| "#{botao[:title]}: #{botao[:url]}" }
    inteiro = [texto, linhas.join("\n")].compact_blank.join("\n\n")
    inteiro if inteiro.bytesize <= LIMITE_DO_TEXTO
  end

  # Os textos do sistema que a pessoa lê, no idioma da conta.
  def self.traduzir(account, chave)
    I18n.with_locale(account.locale) { I18n.t("conversations.messages.meta_ads_comment.#{chave}") }
  end

  def initialize(care, network:, channel: nil)
    @care = care
    @instagram = network.to_s == 'instagram'
    @channel = channel
  end

  # { text:, modelo: } do primeiro privado, para quem envia: `modelo` ({ message:, texto: }) só quando há botão, e então
  # `text` é a saída sem botão (nil quando não cabe).
  def direta(texto = nil)
    corpo = corpo(texto)
    inteiro = com_convite(corpo)
    return { text: inteiro, modelo: nil } if botoes.empty?

    { text: self.class.por_extenso(inteiro, botoes) || self.class.por_extenso(corpo, botoes_da_entrega),
      modelo: { message: self.class.com_botoes(inteiro, botoes), texto: self.class.na_conversa(inteiro, botoes) } }
  end

  # O que a IA escreveu, se couber com o convite e os botões; senão, a mensagem do dono. A Prévia e o Testar mostram o mesmo.
  def corpo(texto)
    texto.present? && cabe?(com_convite(texto)) ? texto : @care.texto_do_privado
  end

  # O que a pessoa recebe depois do caminho: o texto do dono com o botão do link e, quando o arquivo não aparece na conversa,
  # o botão que o abre.
  def botoes_da_entrega(com_arquivo: true)
    [(botao_do_arquivo if com_arquivo && @care.file.attached?), botao_do_link].compact
  end

  private

  def botoes
    @botoes ||= botoes_da_entrega + [botao_do_perfil].compact
  end

  def com_convite(texto)
    @instagram && @care.convite? ? "#{texto}\n\n#{@care.invite_text.strip}" : texto
  end

  def cabe?(texto)
    botoes.empty? ? texto.bytesize <= LIMITE_DO_TEXTO : texto.length <= LIMITE_COM_BOTAO
  end

  def botao_do_link
    @care.button.presence && { type: 'web_url', title: @care.button['title'], url: @care.button['url'] }
  end

  # A página do arquivo (#4001), não o arquivo solto: no navegador de dentro do Instagram o PDF abre e não baixa. O endereço
  # não vence: a pessoa pode abrir dias depois.
  def botao_do_arquivo
    { type: 'web_url', title: self.class.traduzir(@care.account, 'open_file'),
      url: Public::ArquivosDoPrivadoController.url(@care.file.blob, @care.account.locale) }
  end

  def botao_do_perfil
    return unless @instagram && @care.convite? && @channel

    url = Crm::MetaAds::ComentariosIa::PerfilDoInstagram.url(@channel)
    url && { type: 'web_url', title: self.class.traduzir(@care.account, 'see_profile'), url: url }
  end
end

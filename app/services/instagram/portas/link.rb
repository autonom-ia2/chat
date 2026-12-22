# O link do Direct de uma caixa (#4012), do lado da tela: o endereço, a mensagem de quem chega por ele e quantos já chegaram.
#
# - O link nasce pronto e com a mensagem ligada: só recebe quem usa o link, que é novo.
# - O endereço leva o @ de agora e o nosso código. O @ muda quando o dono troca de nome no Instagram; `arroba` guarda o que
#   ele já copiou ou baixou, para a tela mostrar o antigo e o novo até ele dizer que trocou.
class Instagram::Portas::Link
  TIPO = 'link'.freeze
  ENDERECO = 'ig.me/m/'.freeze
  ARROBA_VALE = 1.hour
  ULTIMO_ARROBA_VALE = 1.year
  USUARIO_LIMITE = 30
  SO_NA_TELA_DO_GUIA = ['PUT inboxes/:inbox_id/instagram_link', 'PATCH inboxes/:inbox_id/instagram_link']
                       .index_with('instagram_link').freeze
  FORA_DO_GUIA = ['GET inboxes/:inbox_id/instagram_link', 'POST inboxes/:inbox_id/instagram_link/copiado',
                  'POST inboxes/:inbox_id/instagram_link/trocado'].freeze

  attr_reader :inbox

  def initialize(inbox)
    @inbox = inbox
  end

  def porta
    @porta ||= Instagram::Porta.find_by(chaves) || criar
  end

  # `endereco`: como a pessoa lê; `url`: o que ela cola e o QR Code leva, com o código. nil quando ninguém sabe o @.
  # `antigo`: o endereço de antes, só quando o Instagram confirmou que o @ mudou.
  def na_tela
    { endereco: endereco(arroba), url: arroba && "https://#{endereco(arroba)}?ref=#{porta.codigo}", antigo: (endereco(porta.arroba) if mudou?),
      mensagem: Instagram::Portas::BoasVindas.texto(porta, quem), chegadas: porta.chegadas_count, agente: quem.nome }
  end

  # Levanta ActiveRecord::RecordInvalid quando está vazia ou não cabe.
  def salvar!(texto)
    porta.update!(mensagem: (texto.strip if texto.is_a?(String)))
  end

  # O dono levou o link: a partir daqui, se o @ mudar, ele precisa saber. `na_mao`: o @ do link que a tela mostrava, que
  # pode não ser mais o de agora.
  def copiado!(na_mao = nil)
    levado = usuario(na_mao) || arroba
    porta.update!(arroba: levado) if porta.arroba.nil? && levado
  end

  def trocado!(na_mao = nil)
    porta.update!(arroba: usuario(na_mao) || arroba) if mudou?
  end

  private

  def chaves
    { account_id: inbox.account_id, inbox_id: inbox.id, tipo: TIPO }
  end

  # Outra aba pode ter criado a linha primeiro.
  def criar
    Instagram::Porta.create!(**chaves, ligada: true, mensagem: Instagram::Portas::BoasVindas.pronta(inbox, quem))
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
    Instagram::Porta.find_by!(chaves)
  end

  def quem
    @quem ||= Instagram::Portas::QuemResponde.new(inbox)
  end

  def endereco(usuario)
    usuario && "#{ENDERECO}#{usuario}"
  end

  # Um nome de usuário do Instagram, ou nil: até 30 letras, números, ponto e sublinhado.
  def usuario(texto)
    texto if texto.is_a?(String) && texto.length.between?(1, USUARIO_LIMITE) && texto.delete('a-zA-Z0-9._').empty?
  end

  def mudou?
    porta.arroba.present? && lido.present? && porta.arroba != lido
  end

  def arroba
    lido || porta.arroba || inbox.channel.provider_name.presence
  end

  # O @ que o Instagram diz agora. Sem resposta dele, o último que ele disse: o link antigo não volta por uma falha na leitura.
  def lido
    return @lido if defined?(@lido)

    chave = "instagram_portas:arroba:#{inbox.channel_id}"
    @lido = Rails.cache.fetch(chave, expires_in: ARROBA_VALE, skip_nil: true) do
      ler_arroba&.tap { |agora| Rails.cache.write("#{chave}:ultimo", agora, expires_in: ULTIMO_ARROBA_VALE) }
    end || Rails.cache.read("#{chave}:ultimo")
  end

  def ler_arroba
    channel = inbox.channel
    return if channel.reauthorization_required? || channel.access_token.blank?

    resultado = Instagram::CommentsClient.new(channel).username
    channel.authorization_error! if resultado.token_invalid?
    resultado.data.to_h['username'].presence
  end
end

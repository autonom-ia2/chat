# "Meu WhatsApp caiu" (#4253). Olha o estado de verdade antes de qualquer coisa: conectado, diz isso e não mexe; fora, abre o
# cartão com o QR Code (no celular, o código para colar). Quem pede o QR Code é o cartão, direto ao servidor, pela rota que a
# pessoa pode usar (`Waha::Conexoes::QuemReconecta`): o código nunca passa pelo modelo.
class Autonomia::Guide::NaConversa::Whatsapp
  TIPO = 'whatsapp'.freeze
  CONECTADO = 'WORKING'.freeze

  def initialize(account:, user:, account_user:, client: Waha::Client.new)
    @account = account
    @user = user
    @account_user = account_user
    @client = client
  end

  # `inbox_id`: a caixa que a pessoa disse, ou nil para o Guia achar a que caiu.
  def pedir(contexto, inbox_id = nil)
    escolhidas = inbox_id.present? ? caixas.select { |caixa| caixa.id == inbox_id.to_i } : caixas
    return sem_caixa(inbox_id) if escolhidas.empty?

    fora = escolhidas.reject { |caixa| conectada?(caixa) }
    fora.empty? ? conectadas(escolhidas) : abrir(contexto, fora)
  end

  def para_tela(ids)
    dela = caixas.select { |caixa| ids.to_a.include?(caixa.id) && caminho(caixa) }
    { 'tipo' => TIPO, 'caixas' => dela.map { |caixa| dados(caixa) } } if dela.any?
  end

  private

  def abrir(contexto, fora)
    dela = fora.select { |caixa| caminho(caixa) }
    return quem_pode(fora) if dela.empty?

    contexto.abrir_na_conversa('tipo' => TIPO, 'caixas' => dela.map { |caixa| dados(caixa) })
    aberto(dela)
  end

  # Só as que a pessoa vê na plataforma: as dela, a que recebeu por convite, ou todas para quem vê os canais da conta.
  def caixas
    @caixas ||= por_qr_code.select { |caixa| ve_todas? || dela?(caixa) || caminho(caixa) }
  end

  def por_qr_code
    @account.inboxes.where(channel_type: 'Channel::Api').includes(:channel).order(:id).select { |caixa| caixa.channel&.waha_provider? }
  end

  def ve_todas? = @account_user&.permission_granted?('inbox_view')

  def dela?(caixa)
    @dela ||= InboxMember.where(user_id: @user&.id).pluck(:inbox_id)
    @dela.include?(caixa.id)
  end

  def caminho(caixa)
    @caminhos ||= {}
    @caminhos.fetch(caixa.id) { @caminhos[caixa.id] = quem(caixa).caminho(@user, @account_user) }
  end

  def quem(caixa) = Waha::Conexoes::QuemReconecta.new(caixa)

  # Com o conector desligado, o WhatsApp está de pé e nada chega: conta como fora. Sem resposta do sistema de conexão, vale o
  # que foi visto há pouco.
  def conectada?(caixa)
    return false if Waha::Conexao.conector_desligado?(caixa.id)

    Waha::Conexoes::SemResposta.estado(@client, caixa.channel.additional_attributes.to_h['session'])['status'] == CONECTADO
  rescue Waha::Client::NotFound
    false
  rescue Waha::Client::Error
    Waha::Conexao.no_ar?(caixa)
  end

  def dados(caixa)
    { 'id' => caixa.id, 'name' => caixa.name, 'waha_phone_number' => Waha::NumeroDoCelular.de(caixa.channel), 'via' => caminho(caixa) }
  end

  def nome(caixa) = [caixa.name, Waha::NumeroDoCelular.de(caixa.channel)].compact.uniq.join(', ')

  def nomes(lista) = lista.map { |caixa| "#{nome(caixa)}#{desde(caixa)}" }.join('; ')

  def desde(caixa)
    caiu = Waha::Conexao.abertas.find_by(inbox_id: caixa.id)&.desde
    fuso = ActiveSupport::TimeZone[@account.reporting_timezone.to_s] || Time.zone
    " (fora desde #{caiu.in_time_zone(fuso).strftime('%d/%m às %H:%M')})" if caiu
  end

  def sem_caixa(inbox_id)
    return 'Esta pessoa não vê nenhum WhatsApp ligado por QR Code com esse id. Chame de novo sem caixa_id.' if inbox_id.present?

    'Esta pessoa não vê nenhum WhatsApp ligado por QR Code. O WhatsApp oficial e os outros canais estão em inboxes.'
  end

  def conectadas(lista)
    "Conectado agora: #{nomes_sem_queda(lista)}. Não mexi em nada, e não há o que reconectar. Diga isso à pessoa; se faltam mensagens, " \
      'investigue o motivo.'
  end

  def nomes_sem_queda(lista) = lista.map { |caixa| nome(caixa) }.join('; ')

  def quem_pode(fora)
    pessoas = quem(fora.first).a_quem_pedir.join(' ou ').presence || 'um administrador da conta'
    "Desconectado: #{nomes(fora)}. Esta pessoa não pode reconectar. Diga a ela que peça para #{pessoas} abrir o Guia e escrever: " \
      'meu WhatsApp caiu.'
  end

  def aberto(dela)
    return escolher(dela) if dela.many?

    "Desconectado: #{nomes(dela)}. O cartão logo abaixo da sua resposta já mostra o que ela faz (o QR Code; no celular, o código), " \
      "renova o código e avisa sozinho quando conectar. Diga em uma frase que ele caiu#{', desde quando,' if desde(dela.first)} e que é só " \
      'seguir o cartão. ' \
      'Não explique os passos nem diga que já conectou.'
  end

  def escolher(dela)
    "Desconectados: #{nomes(dela)}. O cartão logo abaixo da sua resposta mostra cada um, e ela toca no que quer religar. " \
      'Pergunte só qual. Se ela responder por escrito ou falando, chame de novo com o caixa_id.'
  end
end

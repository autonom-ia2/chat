# #3761 — o pedido à Meta para liberar as ligações de uma caixa do WhatsApp oficial, com o resultado guardado no canal
# (`calling_request`), para a aba Ligações mostrá-lo em qualquer visita, e não só na que pediu.
#
# O resultado:
# - `enabled`: a Meta liberou;
# - `refused`: a Meta respondeu que não, com o motivo que ela escreve para a pessoa (`reason`, pode faltar) e o código;
# - `no_answer`: a Meta não respondeu (rede, tempo esgotado, erro 5xx ou 408);
# - `failed`: o pedido não chegou a ser feito por algo do nosso lado (horário da caixa, configuração do canal).
#
# Passageiro, pedimos de novo sozinhos (PedidoDaMetaJob), em ESPERAS, e `retry_at` diz quando. Passageiro é só o que a
# Meta e o código já tratam assim (a mesma regra de Meta::WabaDatasetClient): sem resposta, 429 e os códigos de limite e
# de falha temporária da Graph API. O resto é definitivo: a tela oferece pedir de novo e a ajuda da equipe.
class Whatsapp::Ligacoes::PedidoDaMeta
  ESPERAS = [5.minutes, 30.minutes, 2.hours].freeze
  REDE = Meta::WabaDatasetClient::NETWORK_ERRORS
  CODIGOS_PASSAGEIROS = Meta::WabaDatasetClient::TRANSIENT_CODES
  MUITOS_PEDIDOS = 429
  TEMPO_ESGOTADO = 408
  MOTIVO_MAXIMO = 500

  def initialize(channel)
    @channel = channel
  end

  # Pede agora (a pessoa, tentativa 1; o job, as seguintes). Sem erro, nil; senão o erro, já guardado no canal.
  def pedir(tentativa: 1)
    @channel.enable_voice_calling!
    gravar('status' => 'enabled', 'at' => agora)
    nil
  rescue StandardError => e
    falhou(e, tentativa)
    e
  end

  # Quem desliga as ligações desiste do pedido: a próxima tentativa marcada não acontece.
  def esquecer
    gravar({})
  end

  private

  def falhou(erro, tentativa)
    registro, passageiro = resultado(erro)
    espera = ESPERAS[tentativa - 1] if passageiro
    registro = registro.merge('at' => agora, 'attempt' => tentativa, 'retry_at' => espera && (Time.current + espera).iso8601)
    gravar(registro.compact)
    Rails.logger.warn("[voz] pedido de ligações à Meta channel=#{@channel.id} status=#{registro['status']} " \
                      "code=#{registro['code'].inspect} tentativa=#{tentativa} de_novo=#{espera.present?}")
    Whatsapp::Ligacoes::PedidoDaMetaJob.set(wait: espera).perform_later(@channel.id, tentativa + 1, registro['retry_at']) if espera
  end

  # -> [o que guardar, se é passageiro]
  def resultado(erro)
    return [{ 'status' => 'no_answer' }, true] if sem_resposta?(erro)
    return [{ 'status' => 'failed' }, false] unless erro.is_a?(meta_error)

    motivo = erro.user_message.to_s.truncate(MOTIVO_MAXIMO).presence
    [{ 'status' => 'refused', 'reason' => motivo, 'code' => erro.code },
     erro.http_code.to_i == MUITOS_PEDIDOS || CODIGOS_PASSAGEIROS.include?(erro.code)]
  end

  def sem_resposta?(erro)
    return true if REDE.any? { |classe| erro.is_a?(classe) }

    erro.is_a?(meta_error) && (erro.http_code.to_i >= 500 || erro.http_code.to_i == TEMPO_ESGOTADO)
  end

  def meta_error
    Enterprise::Whatsapp::Providers::WhatsappCloudCallSettings::MetaError
  end

  # Só a coluna do pedido: o provider_config (credenciais) e as validações do canal, que chamam a Meta, ficam de fora.
  def gravar(registro)
    @channel.update_column(:calling_request, registro) # rubocop:disable Rails/SkipsModelValidations
  end

  def agora
    Time.current.iso8601
  end
end

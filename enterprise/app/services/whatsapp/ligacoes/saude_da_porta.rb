# A saúde da porta oficial (#3759, item 1): se ela cai (VPS, contêiner, certificado, rede), a ligação da API oficial toca
# para a equipe, como numa caixa sem agente, em vez de a agente atender uma ligação que cai logo depois do toque.
#
# Dois sinais, guardados no Redis da stack (a pergunta `no_ar?` não chama a rede na hora da ligação):
# - o batimento (SaudeDaPortaJob, a cada minuto, `GET /saude`): fora depois de FALHAS_PARA_CAIR falhas seguidas (sem
#   resposta, HTTP de erro, `ok` falso ou `parando`), para um soluço não virar alarme;
# - a ligação real (PortaOficial#pedir): a porta que não respondeu numa ligação já é o sinal, e cai na hora.
# De volta depois de BOAS_PARA_VOLTAR batimentos bons seguidos. O estado vence em VALIDADE sem batimento: se o job parar,
# a porta não fica "fora" para sempre (e as ligações tocando para a equipe sem ninguém saber por quê).
module Whatsapp::Ligacoes::SaudeDaPorta
  # A queda que a equipe da plataforma vê no que já acompanha (Sentry, com SENTRY_DSN; e o log com o prefixo fixo
  # `[porta] fora`, para o filtro do CloudWatch). Uma por queda, na passagem para fora, nunca uma por batimento.
  class PortaFora < StandardError; end

  CHAVE = 'whatsapp:porta_oficial:saude'.freeze
  # Os recursos que a porta anuncia no `GET /saude` ("listen", #3890), do último batimento que respondeu.
  RECURSOS = 'whatsapp:porta_oficial:recursos'.freeze
  OUVIR = 'listen'.freeze
  FALHAS_PARA_CAIR = 3
  BOAS_PARA_VOLTAR = 2
  PRAZO = 3
  VALIDADE = 10.minutes.to_i
  TENTATIVAS = 3

  module_function

  def no_ar?
    estado['fora'] != true
  end

  # -> { 'fora', 'desde', 'motivo', 'falhas', 'boas' }, ou {} sem batimento recente.
  def estado
    ler(Redis::Alfred.get(CHAVE))
  end

  # A porta deixa ouvir a ligação ao vivo (#3890): no ar e com "listen" nos recursos.
  def ouve?
    no_ar? && recursos.include?(OUVIR)
  end

  # Sem batimento há VALIDADE, nenhum: a porta antiga, que não anuncia nada, também fica sem.
  def recursos
    ler_lista(Redis::Alfred.get(RECURSOS)).grep(String)
  end

  def guardar_recursos!(lista)
    Redis::Alfred.setex(RECURSOS, Array(lista).grep(String).uniq.to_json, VALIDADE)
  end

  def ler_lista(valor)
    dados = JSON.parse(valor.to_s)
    dados.is_a?(Array) ? dados : []
  rescue JSON::ParserError
    []
  end

  # O batimento: `motivo` nil quando a porta respondeu bem.
  def bateu!(motivo)
    atualizar { |atual| motivo.nil? ? boa(atual) : falha(atual, motivo) }
  end

  # A porta falhou numa ligação de verdade: fora já, e só volta com os batimentos bons.
  def caiu!(motivo)
    atualizar do |atual|
      novo = atual.merge('falhas' => FALHAS_PARA_CAIR, 'boas' => 0, 'motivo' => motivo, 'fora' => true)
      novo['desde'] = Time.zone.now.to_i unless atual['fora'] == true
      novo
    end
  end

  # Ler, mudar e gravar de uma vez (WATCH/MULTI): o batimento e a ligação escrevem ao mesmo tempo, e um não apaga o
  # que o outro gravou (a queda que some sem os batimentos bons). Quem perdeu a corrida lê de novo e refaz.
  def atualizar
    TENTATIVAS.times do
      atual, novo = Redis::Alfred.with do |redis|
        redis.watch(CHAVE) do
          atual = ler(redis.get(CHAVE))
          novo = yield(atual)
          [atual, novo] if gravar(redis, novo)
        end
      end
      next unless novo

      avisar(atual, novo)
      return novo
    end
    Rails.logger.warn("[porta] saúde não gravada: #{TENTATIVAS} corridas perdidas")
    nil
  end

  # nil quando outro escritor mudou a chave depois do WATCH (o MULTI não roda).
  def gravar(redis, novo)
    redis.multi { |tx| tx.set(CHAVE, novo.to_json, ex: VALIDADE) }
  end

  def ler(valor)
    dados = JSON.parse(valor.to_s)
    dados.is_a?(Hash) ? dados : {}
  rescue JSON::ParserError
    {}
  end

  def boa(atual)
    boas = atual['boas'].to_i + 1
    novo = atual.merge('boas' => boas, 'falhas' => 0)
    return novo unless atual['fora'] == true && boas >= BOAS_PARA_VOLTAR

    novo.merge('fora' => false, 'desde' => Time.zone.now.to_i, 'motivo' => nil)
  end

  def falha(atual, motivo)
    falhas = atual['falhas'].to_i + 1
    novo = atual.merge('falhas' => falhas, 'boas' => 0, 'motivo' => motivo)
    return novo if atual['fora'] == true || falhas < FALHAS_PARA_CAIR

    novo.merge('fora' => true, 'desde' => Time.zone.now.to_i)
  end

  # A mudança, com o motivo, só na passagem: é por ela que a equipe da plataforma vê a queda até o e-mail (PR 2).
  def avisar(atual, novo)
    return if (atual['fora'] == true) == (novo['fora'] == true)

    if novo['fora'] == true
      ChatwootExceptionTracker.new(PortaFora.new("[porta] fora motivo=#{novo['motivo']}")).capture_exception
    else
      Rails.logger.info('[porta] de volta')
    end
  end
end

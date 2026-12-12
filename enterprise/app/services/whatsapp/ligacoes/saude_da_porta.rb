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
  CHAVE = 'whatsapp:porta_oficial:saude'.freeze
  FALHAS_PARA_CAIR = 3
  BOAS_PARA_VOLTAR = 2
  PRAZO = 3
  VALIDADE = 10.minutes.to_i

  module_function

  def no_ar?
    estado['fora'] != true
  end

  # -> { 'fora', 'desde', 'motivo', 'falhas', 'boas' }, ou {} sem batimento recente.
  def estado
    dados = JSON.parse(Redis::Alfred.get(CHAVE).to_s)
    dados.is_a?(Hash) ? dados : {}
  rescue JSON::ParserError
    {}
  end

  # O batimento: `motivo` nil quando a porta respondeu bem.
  def bateu!(motivo)
    atual = estado
    novo = motivo.nil? ? boa(atual) : falha(atual, motivo)
    avisar(atual, novo)
    guardar(novo)
  end

  # A porta falhou numa ligação de verdade: fora já, e só volta com os batimentos bons.
  def caiu!(motivo)
    atual = estado
    novo = atual.merge('falhas' => FALHAS_PARA_CAIR, 'boas' => 0, 'motivo' => motivo, 'fora' => true)
    novo['desde'] = Time.zone.now.to_i unless atual['fora'] == true
    avisar(atual, novo)
    guardar(novo)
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

  # A mudança fica no log da stack, com o motivo: é por ele que a equipe da plataforma vê a queda (o e-mail é o PR 2).
  def avisar(atual, novo)
    return if (atual['fora'] == true) == (novo['fora'] == true)

    if novo['fora'] == true
      Rails.logger.error("[porta] fora motivo=#{novo['motivo']}")
    else
      Rails.logger.info('[porta] de volta')
    end
  end

  def guardar(novo)
    Redis::Alfred.set(CHAVE, novo.to_json, ex: VALIDADE)
    novo
  end
end

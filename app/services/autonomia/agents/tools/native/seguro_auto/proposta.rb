# A PROPOSTA DO SEGURO AUTO JUSTOS antes do convert (#3273, T14): resolve os dados da proposta a partir dos parâmetros
# do modelo e da última cotação, confere a forma deles, calcula a chave de idempotência e monta o corpo do
# `POST /brokers/quote/convert-formal-quote`. Sem IO: quem chama a Justos e grava é a `gerar_proposta_seguro_auto`.
#
# OS DADOS RESOLVIDOS (contratos T14 do ledger, T16 correções 1 e 3): texto vazio ("") vale como ausente. E-mail
# ausente usa o guardado na cotação; telefone ausente usa o guardado ou o do contato da conversa; `inicio_vigencia`
# ausente é "assim que pagar" (`scheduling_date` null). O código CI é o guardado na cotação, só na renovação.
#
# A CHAVE (`Chaves.da_proposta`) recebe os valores CRUS já resolvidos: a normalização dela é a única (T10 correções 1 e
# 2). O corpo usa o telefone na mesma forma da chave (`Chaves.telefone_canonico`: só dígitos, sem zero de operadora e
# sem DDI 55), conferido com 10 ou 11 dígitos antes do convert (T10 correção 3; lição 14 da Bia: dado errado o agente
# pede ao cliente).
#
# Só anual (C18): `policy_type` é sempre o do `Justos::Cliente::ANUAL`, com `installments` inteiro. O preço nunca sai
# daqui: o `total` é o da faixa das parcelas, guardado na cotação (`POST /pricing`, R2). Nada daqui vai a log.
class Autonomia::Agents::Tools::Native::SeguroAuto::Proposta
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  DIGITOS_DO_TELEFONE = (10..11)

  attr_reader :cotacao

  # `params`: os do modelo (chaves em texto); `telefone_do_contato`: o da conversa (ou nil); `hoje`: a data na conta.
  def initialize(cotacao:, params:, telefone_do_contato:, hoje:)
    @cotacao = cotacao
    @params = params
    @telefone_do_contato = telefone_do_contato
    @hoje = hoje
  end

  # A faixa de preço que contém `parcelas` no plano guardado. -> o total dela (texto), ou nil.
  def self.total_da_faixa(plano, parcelas)
    faixa = Array(plano.to_h.dig('precos', 'faixas')).find { |item| parcelas.to_i.between?(item['de'].to_i, item['ate'].to_i) }
    faixa&.fetch('total')
  end

  def plano
    @params['plano'].to_s.strip
  end

  def plano_da_cotacao
    cotacao.plano(plano)
  end

  # -> Integer ou nil (`'10'` = 10).
  def parcelas
    Integer(@params['parcelas'].to_s, 10, exception: false)
  end

  def maximo
    plano_da_cotacao.to_h.dig('precos', 'max_parcelas')
  end

  def parcelas_validas?
    !parcelas.nil? && !maximo.nil? && parcelas.between?(1, maximo.to_i)
  end

  # Os nomes dos campos que faltam ou vieram fora da forma, na ordem em que o resumo os mostra.
  def faltando
    [('email' unless email_valido?), ('telefone' unless telefone_valido?), ('inicio_vigencia' unless inicio_valido?)].compact
  end

  def sem_codigo_ci?
    cotacao.renovacao? && ci.to_s.strip.empty?
  end

  def chave
    SeguroAuto::Chaves.da_proposta(cotacao_id: cotacao.id, plano: plano, selecao: plano_da_cotacao.to_h['selecao'],
                                   parcelas: @params['parcelas'], email: email, telefone: telefone,
                                   inicio: @params['inicio_vigencia'], ci: ci)
  end

  # O corpo do convert (chamar só depois de `parcelas_validas?`, `faltando` vazio e `sem_codigo_ci?` falso).
  def corpo
    corpo = { 'quote_uuid' => cotacao.quote_id, 'email' => email.to_s.strip,
              'given_phone_number' => SeguroAuto::Chaves.telefone_canonico(telefone),
              'policy_type' => Autonomia::Seguradoras::Justos::Cliente::ANUAL, 'installments' => parcelas,
              'scheduling_date' => inicio&.iso8601 }
    cotacao.renovacao? ? corpo.merge('ci_code' => ci.to_s.strip) : corpo
  end

  # A reserva, gravada sob a trava antes do PUT, e o marcador do convert, gravado sob a trava antes de o convert sair
  # (contrato T14, T10 correção 3; T14 correção 1). Sem dado pessoal.
  def reserva
    { 'chave' => chave, 'estado' => SeguroAuto::PropostaNoMesmoCarro::RESERVADA, 'tentada_em' => Time.current.iso8601 }
  end

  def marcador
    { 'chave' => chave, 'estado' => SeguroAuto::PropostaNoMesmoCarro::ENVIANDO, 'tentada_em' => Time.current.iso8601 }
  end

  # A proposta gerada, ainda sem o link (ele vem depois, `link_do_app`). Sem dado pessoal.
  def gerada
    { 'chave' => chave, 'estado' => SeguroAuto::PropostaNoMesmoCarro::GERADA, 'plano' => plano, 'parcelas' => parcelas,
      'gerada_em' => Time.current.iso8601, 'link' => nil }
  end

  # O e-mail e o telefone usados nesta proposta, para a cotação guardar os que ela ainda não tem (T14 correção 1): a
  # repetição que os omite cai neles e tem a mesma chave. Sem nunca trocar um valor já guardado (quem grava confere).
  def contato
    { 'email' => email.to_s.strip, 'telefone' => SeguroAuto::Chaves.telefone_canonico(telefone) }
  end

  private

  def dados
    cotacao.dados_pessoais.to_h
  end

  def email
    vindo('email') || dados['email']
  end

  def telefone
    vindo('telefone') || dados['telefone'] || @telefone_do_contato.presence
  end

  def ci
    cotacao.condicoes.to_h['codigo_ci'] if cotacao.renovacao?
  end

  # O valor como veio, quando veio com texto; "" e só espaço valem como ausente.
  def vindo(campo)
    valor = @params[campo]
    valor unless valor.to_s.strip.empty?
  end

  # Com um @ que tem algo antes e depois, e sem espaço.
  def email_valido?
    texto = email.to_s.strip
    antes, depois = texto.split('@', 2)
    texto.split.size == 1 && antes.present? && depois.present?
  end

  def telefone_valido?
    DIGITOS_DO_TELEFONE.cover?(SeguroAuto::Chaves.telefone_canonico(telefone).length)
  end

  # Ausente = assim que pagar; com data, hoje ou depois.
  def inicio_valido?
    return true if vindo('inicio_vigencia').nil?

    !inicio.nil? && inicio >= @hoje
  end

  def inicio
    texto = vindo('inicio_vigencia')
    Date.iso8601(texto.to_s.strip) unless texto.nil?
  rescue Date::Error
    nil
  end
end

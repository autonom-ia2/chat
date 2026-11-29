# A PROPOSTA JÁ FEITA PARA ESTE CARRO, no Seguro Auto Justos (#3273, T13; contratos T13 e T14 do ledger: T16 correções 1
# e 2, T10 correção 3). A Justos não cancela proposta pela API, e um PUT com outro plano numa cotação já convertida tem
# efeito desconhecido nela: depois da proposta, a escolha de outro plano (T13) e a correção de dado da proposta (T14) não
# vão à Justos; a equipe confere no portal.
#
# Conta a própria cotação com `proposta` preenchida (a gerada ou o marcador do convert, `estado: 'enviando'`) e outra
# cotação DESTE agente na conversa com proposta e o mesmo carro: a mesma placa OU o mesmo chassi de `dados_pessoais`,
# contando o que o cliente deu (`placa` ou `chassi`, T12 correção 1) e o que a consulta da Justos devolveu
# (`placa_da_justos` e `chassi_da_justos`, T13 correção 1). Assim o carro achado pela placa numa cotação e pelo chassi
# em outra é o mesmo; a cotação antiga, sem os da Justos, compara só o que o cliente deu. Outro carro é cotação nova e
# segue (7.16).
#
# `dados_pessoais` é cifrado: a comparação é em Ruby, sobre as cotações com proposta da conversa (poucas). Nada aqui vai
# a log nem ao modelo.
#
# A SITUAÇÃO DA PROPOSTA (T14 correção 1). `proposta` passa por quatro estados: `reservada` (a conferência passou e o PUT
# vai sair), `enviando` (o convert vai sair ou está saindo), `incerta` (o convert falhou sem resposta certa: pode ter
# saído) e `gerada`. Reserva ou `enviando` com `tentada_em` há menos de `EM_CURSO` é proposta EM CURSO (outra chamada
# trabalhando: esperar). `enviando` mais velho: a chamada morreu no meio do convert e ela vale como `incerta` (a equipe
# confere). A reserva mais velha é ABANDONADA (correção 3): o convert só sai depois do `enviando`, então nada saiu; não
# conta como proposta e a próxima reserva a retira sob a trava. Nenhuma em curso ou incerta é devolvida como proposta
# guardada, e nenhuma deixa outra chamada fazer PUT ou convert.
# `EM_CURSO` cobre a chamada mais lenta de cada etapa (T14 correção 3: era 60 s). O pior convert depois do `enviando`: a
# entrada (token e login com a abertura, até 11 s, `Justos::Requisicao`), o convert (abertura 2 s + leitura 30 s), o
# 401/403 do Bearer guardado, a entrada de novo (11 s) e a repetição do convert (32 s): cerca de 86 s. O PUT, bem menos.
# Renovar `tentada_em` antes da repetição do 401 exigiria escrever no banco de dentro do cliente HTTP; um prazo fixo que
# cobre o pior caso é mais simples e não espalha estado.
module Autonomia::Agents::Tools::Native::SeguroAuto::PropostaNoMesmoCarro
  NOTAS = Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto::NOTAS
  Ficha = Autonomia::Agents::Tools::Native::SeguroAuto::FichaDaCotacaoAuto
  CAMPOS = { 'placa' => ['placa', Ficha::PLACA_DA_JUSTOS], 'chassi' => ['chassi', Ficha::CHASSI_DA_JUSTOS] }.freeze
  EM_CURSO = 90.seconds
  RESERVADA = 'reservada'.freeze
  ENVIANDO = 'enviando'.freeze
  INCERTA = 'incerta'.freeze
  GERADA = 'gerada'.freeze

  module_function

  # -> :em_curso, :incerta ou :gerada (a proposta guardada, com ou sem link). A reserva velha (abandonada) não chega aqui:
  # `da` não a conta.
  def situacao(proposta, agora = Time.current)
    estado = proposta.to_h['estado']
    return :gerada unless [RESERVADA, ENVIANDO, INCERTA].include?(estado)
    return :incerta if estado == INCERTA

    recente?(proposta.to_h['tentada_em'], agora) ? :em_curso : :incerta
  end

  # A reserva mais velha que `EM_CURSO` (T14 correção 3): o convert só sai depois do `enviando` commitado, então ela
  # garante que nada saiu. Vale como sem proposta; a próxima reserva da proposta a retira sob a trava (`abandonadas`).
  def abandonada?(proposta, agora = Time.current)
    proposta.to_h['estado'] == RESERVADA && !recente?(proposta.to_h['tentada_em'], agora)
  end

  # A cotação conta como tendo proposta: preenchida e não abandonada.
  def com_proposta?(cotacao)
    cotacao.proposta.present? && !abandonada?(cotacao.proposta)
  end

  def recente?(tentada_em, agora)
    momento = Time.iso8601(tentada_em.to_s)
    momento > agora - EM_CURSO
  rescue ArgumentError
    false
  end

  # -> a cotação com a proposta deste carro (a própria, ou a mais antiga das outras), ou nil.
  def da(cotacao)
    return cotacao if com_proposta?(cotacao)

    outras_do_carro(cotacao).find { |outra| com_proposta?(outra) }
  end

  # As reservas abandonadas deste carro (esta cotação e as outras), para quem está sob a trava retirar.
  def abandonadas(cotacao)
    [cotacao, *outras_do_carro(cotacao)].select { |uma| abandonada?(uma.proposta) }
  end

  # As outras cotações deste agente na conversa, com proposta guardada e o mesmo carro, da mais antiga.
  def outras_do_carro(cotacao)
    carro = identificadores(cotacao)
    return [] if carro.values.all?(&:empty?)

    Autonomia::Agents::CotacaoDeAuto.where(conversation_id: cotacao.conversation_id, autonomia_agent_id: cotacao.autonomia_agent_id)
                                    .where.not(id: cotacao.id).where.not(proposta: nil).order(:id)
                                    .select { |outra| outra.proposta.present? && mesmo_carro?(identificadores(outra), carro) }
  end

  # -> { 'placa' => [...], 'chassi' => [...] }: as placas e os chassis que a cotação guardou, sem repetir.
  def identificadores(cotacao)
    dados = cotacao.dados_pessoais.to_h
    CAMPOS.transform_values { |chaves| dados.values_at(*chaves).compact_blank.uniq }
  end

  # A mesma placa OU o mesmo chassi.
  def mesmo_carro?(primeiro, segundo)
    CAMPOS.keys.any? { |campo| primeiro[campo].intersect?(segundo[campo]) }
  end

  # A nota "o cliente pediu mudança depois da proposta" (outro plano no `escolher`, outro dado na proposta: o texto serve
  # aos dois, T13 correção 1), uma por conversa e cotação com proposta (`NotaNaHora` não levanta).
  def avisar_equipe(conversation:, com_proposta:)
    Autonomia::Insurance::NotaNaHora.postar(conversation, I18n.t("#{NOTAS}.proposta_ja_gerada"),
                                            chave: "justos:proposta_ja_gerada:#{conversation.id}:#{com_proposta.id}")
  end
end

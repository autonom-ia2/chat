# GERAR PROPOSTA DO SEGURO AUTO (#3273, T14): o caminho do dinheiro do contratado Seguro Auto Justos. Grava o plano
# escolhido como ANUAL, faz o convert da cotação em proposta formal e devolve o link do app, onde o cliente paga (a
# Justos manda o PDF da proposta por e-mail). Não posta nada: o link vira botão pela interação (host na instrução).
#
# A JUSTOS NÃO CANCELA PROPOSTA PELA API: um convert duplicado não se desfaz. Por isso, ANTES de tudo (antes até de
# `cliente_confirmou_resumo`; contratos T14 do ledger, R-C5), a proposta já feita para este carro (`PropostaNoMesmoCarro`)
# decide: em curso noutra chamada recusa `proposta_auto_em_andamento`; incerta, `proposta_auto_incerta`; a mesma chave
# devolve a guardada (só pede o link, se ele faltou), mesmo com a cotação vencida; outra chave recusa
# `proposta_ja_gerada` com a nota à equipe (o agente diz ao cliente e a Atribuição decide a passagem).
#
# SEM PROPOSTA, NA ORDEM, sem chegar à Justos: o resumo confirmado, a cotação (`LeituraDaCotacaoAuto`), as parcelas nas
# faixas do plano, e-mail, telefone e início na forma (`dados_da_cotacao_auto` com `faltando`) e o código CI na renovação.
#
# DEPOIS (`EnvioDaPropostaAuto`, T14 correção 1): a reserva sob a trava da conversa e do agente, o PUT anual SEMPRE antes
# do convert (R1, R7, R-C4; fora de transação, R-P20; falhou, a reserva sai), `enviando` sob a trava e o convert. A
# falha do PUT e a do link vão a `FalhasDoAuto.tratar` (a proposta sem link fica guardada e a repetição só pede o link);
# a do convert, e só ela, a `tratar_proposta` (correção 3: e-mail de outro CPF e, na primeira vez no carro, versão FIPE
# que não confere voltam ao cliente; o 2xx sem registro tem nota própria). O modelo recebe só o link, o plano, as
# parcelas, o total da faixa e os avisos: nunca dado pessoal nem comissão (R4, R5).
class Autonomia::Agents::Tools::Native::GerarPropostaSeguroAuto < Autonomia::Agents::Tools::Native::Base
  include Autonomia::Agents::Tools::Native::SeguroAuto::LeituraDaCotacaoAuto
  include Autonomia::Agents::Tools::Native::SeguroAuto::RecusasDaPropostaAuto

  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Justos = Autonomia::Seguradoras::Justos
  Entrega = Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao
  # O que vem depois do pagamento, que o agente explica com as palavras dele (instrução 7.15).
  AVISOS = %w[email_da_justos app_com_telemetria vistoria_72h rastreador teste_80km].freeze
  # `{ "a": 1, "b": 2 }`: o botão de link só reconhece o endereço que é uma palavra separada por espaço (#3246).
  JSON_COM_ESPACO = Autonomia::Agents::Tools::Native::GerarPropostaSeguroViagem::JSON_COM_ESPACO

  class << self
    include Autonomia::Agents::Tools::Native::PortaDoContratado

    # ESCREVE: grava o plano anual e cria a proposta na Justos.
    def escreve? = true

    def slug
      'gerar_proposta_seguro_auto'
    end

    def tool_name
      'Gerar proposta do seguro auto'
    end

    def description
      'Grava na Justos o plano ANUAL escolhido da última cotação de auto, gera a proposta com as parcelas e devolve o link ' \
        'do app (link_do_app), onde o cliente paga, e os avisos do que vem depois. Chame só depois do "sim" do cliente ao ' \
        'resumo. O preço é o da cotação; nunca informe outro.'
    end

    def args_registraveis
      %w[plano parcelas cliente_confirmou_resumo]
    end

    def params
      [
        { 'name' => 'plano', 'type' => 'string', 'required' => true,
          'description' => 'A chave do plano escolhido, como veio em `planos` (completo, terceiros, roubo_e_furto, ' \
                           'personalizado ou ajuste_N).' },
        { 'name' => 'parcelas', 'type' => 'integer', 'required' => true,
          'description' => 'Em quantas vezes: 1 é à vista; no máximo o `max_parcelas` do plano.' },
        { 'name' => 'email', 'type' => 'string', 'required' => false,
          'description' => 'E-mail do cliente, o mesmo do app da Justos; null quando ele já veio na cotação.' },
        { 'name' => 'telefone', 'type' => 'string', 'required' => false,
          'description' => 'Telefone com DDD, só se o cliente deu outro; null usa o desta conversa.' },
        { 'name' => 'inicio_vigencia', 'type' => 'string', 'required' => false,
          'description' => 'Início do seguro, AAAA-MM-DD: repita a data que o cliente deu, mesmo se já veio na cotação; ' \
                           'null só para assim que pagar.' },
        { 'name' => 'cliente_confirmou_resumo', 'type' => 'boolean', 'required' => true,
          'description' => 'true só quando o cliente disse "sim" ao resumo; false numa correção depois da proposta.' }
      ]
    end
  end

  def call
    cotacao = ultima_cotacao_auto
    com_proposta = cotacao && SeguroAuto::PropostaNoMesmoCarro.da(cotacao)
    return depois_da_proposta(cotacao, com_proposta) if com_proposta
    return sem_resumo_confirmado unless params['cliente_confirmou_resumo'] == true

    conferir_e_gerar(cotacao)
  rescue Justos::Cliente::Erro => e
    falhou(e)
  rescue SeguroAuto::ReservaDaGravacao::Impedida => e
    depois_da_proposta(e.cotacao, e.com_proposta)
  end

  private

  def conferir_e_gerar(cotacao)
    return recusa_sem_cotacao_auto if cotacao.nil?
    return recusa_da_cotacao_vencida if cotacao.vencida?
    return recusa_do_plano_inexistente(cotacao, 'plano') if cotacao.plano(chave_do_plano).nil?

    proposta = proposta_de(cotacao)
    return parcelas_fora_da_faixa(proposta.maximo) unless proposta.parcelas_validas?
    return contato_invalido(proposta.faltando) if proposta.faltando.any?
    return sem_codigo_ci if proposta.sem_codigo_ci?

    gerar(cotacao, proposta)
  end

  # A reserva sob a trava, o PUT anual (o PDF guardado do mesmo plano que ainda não saiu volta como cartão, T11 correção
  # 3), a conferência e o convert (`EnvioDaPropostaAuto`).
  def gerar(cotacao, proposta)
    impedido = envio.reservar(cotacao, proposta)
    return depois_do_envio(impedido, cotacao) if impedido

    gravado = gravar_com_reserva(cotacao, proposta)
    delivery.trocar_cartao(Entrega.cartao(gravado[:cotacao])) if gravado[:pdf] && !Entrega.saiu?(gravado[:cotacao])
    depois_do_envio(envio.enviar(gravado[:cotacao], proposta), cotacao)
  end

  # O PUT que falhou não deixa a reserva: nada foi à Justos além dele, e a próxima chamada pode tentar de novo.
  def gravar_com_reserva(cotacao, proposta)
    SeguroAuto::Gravacao.gravar!(cliente: cliente, cotacao: cotacao, chave_do_plano: proposta.plano, com_pdf: false,
                                 reserva_da_proposta: proposta.chave)
  rescue Justos::Cliente::Erro
    envio.retirar_reserva(cotacao, proposta)
    raise
  end

  def depois_do_envio(resultado, cotacao)
    case resultado.estado
    when :gerada then com_link(resultado.cotacao)
    when :ja_tinha then depois_da_proposta(resultado.cotacao, resultado.com_proposta)
    when :em_andamento then em_andamento
    when :gravacao_mudou then falhou(Justos::Cliente::Erro.new(Justos::Codigos::INDISPONIVEL))
    when :gerada_sem_registro then sem_registro(cotacao)
    else falhou_no_convert(resultado.erro, cotacao)
    end
  end

  # O 2xx com o banco falhando: a proposta saiu (nota própria, T14 correção 3).
  def sem_registro(cotacao)
    SeguroAuto::FalhasDoConvert.proposta_sem_registro(acao: self.class.slug, agent: agent, conversation: conversa, cotacao_id: cotacao.id)
  end

  # O "veículo não confere" troca a versão só na primeira vez neste carro (`VersaoDoConvert`, correção 3).
  def falhou_no_convert(erro, cotacao)
    if SeguroAuto::VersaoDoConvert.trocavel!(erro, cotacao)
      return SeguroAuto::FalhasDoConvert.versao_nao_confere(erro, acao: self.class.slug, agent: agent, conversation: conversa)
    end

    SeguroAuto::FalhasDoAuto.tratar_proposta(erro, acao: self.class.slug, agent: agent, conversation: conversa, cotacao_id: cotacao.id)
  end

  # A proposta deste carro: em curso noutra chamada, incerta (a equipe confere), a mesma de novo ou outra.
  def depois_da_proposta(cotacao, com_proposta)
    case SeguroAuto::PropostaNoMesmoCarro.situacao(com_proposta.proposta)
    when :em_curso then em_andamento
    when :incerta then convert_ja_tentado(com_proposta)
    else mesma_ou_outra(cotacao, com_proposta)
    end
  end

  def mesma_ou_outra(cotacao, com_proposta)
    return com_link(cotacao) if com_proposta.id == cotacao.id && com_proposta.proposta['chave'] == proposta_de(cotacao).chave

    ja_gerada(com_proposta)
  end

  # A proposta gerada com o link; sem ele (a chamada do link falhou antes), só pede o link e o guarda.
  def com_link(cotacao)
    guardada = cotacao.proposta.to_h
    return resposta(cotacao, guardada) if guardada['link'].present?

    link = cliente.link_do_app(cotacao.quote_id)
    lida = envio.guardar_link(cotacao, link)
    resposta(lida, lida.proposta)
  end

  def resposta(cotacao, guardada)
    plano = cotacao.plano(guardada['plano']).to_h
    total = SeguroAuto::Proposta.total_da_faixa(plano, guardada['parcelas'])
    JSON.generate({ link_do_app: guardada['link'], plano: guardada['plano'], nome: plano['nome'], parcelas: guardada['parcelas'],
                    total: total && Autonomia::Agents::Tools::Native::SeguroViagem::Dinheiro.brl(total), avisos: AVISOS },
                  JSON_COM_ESPACO)
  end

  def envio
    @envio ||= SeguroAuto::EnvioDaPropostaAuto.new(cliente: cliente)
  end

  def proposta_de(cotacao)
    SeguroAuto::Proposta.new(cotacao: cotacao, params: params, telefone_do_contato: conversa&.contact&.phone_number,
                             hoje: Crm::Timezone::Resolver.new(account: account).zone_or_default.today)
  end

  # Nunca `plano` nem `pedido` como nome de método: `plano` é o parâmetro; `pedido` é do `Native::Base`.
  def chave_do_plano
    params['plano'].to_s.strip
  end
end

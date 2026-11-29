# GERAR PROPOSTA DO SEGURO AUTO (#3273, T14): o caminho do dinheiro do contratado Seguro Auto Justos. Grava o plano
# escolhido como ANUAL, faz o convert da cotação em proposta formal e devolve o link do app, onde o cliente paga (a
# Justos manda o PDF da proposta por e-mail). Não posta nada: o link vira botão pela interação (host na instrução).
#
# A JUSTOS NÃO CANCELA PROPOSTA PELA API: um convert duplicado não se desfaz. Por isso, ANTES de tudo (antes até de
# `cliente_confirmou_resumo`; contratos T14 do ledger, R-C5), a proposta já feita para este carro (`PropostaNoMesmoCarro`)
# decide: o marcador de um convert sem resposta certa recusa `proposta_auto_incerta`; a mesma chave devolve a guardada
# (só pede o link, se ele faltou), mesmo com a cotação vencida; outra chave recusa `proposta_ja_gerada` com a nota à
# equipe (o agente diz ao cliente e a Atribuição decide a passagem).
#
# SEM PROPOSTA, NA ORDEM, sem chegar à Justos: o resumo confirmado, a cotação (`LeituraDaCotacaoAuto`), as parcelas nas
# faixas do plano, e-mail, telefone e início na forma (`dados_da_cotacao_auto` com `faltando`) e o código CI na renovação.
#
# DEPOIS: o PUT anual SEMPRE antes do convert (R1, R7, R-C4; `Gravacao.gravar!` fora de transação, R-P20) e o convert
# pela `EnvioDaPropostaAuto` (marcador commitado antes). A falha do PUT e a do link vão a `FalhasDoAuto.tratar` (a
# proposta sem link fica guardada e a repetição só pede o link); a do convert, e só ela, a `tratar_proposta`. O modelo
# recebe só o link, o plano, as parcelas, o total da faixa e os avisos: nunca dado pessoal nem comissão (R4, R5).
class Autonomia::Agents::Tools::Native::GerarPropostaSeguroAuto < Autonomia::Agents::Tools::Native::Base
  include Autonomia::Agents::Tools::Native::SeguroAuto::LeituraDaCotacaoAuto

  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto
  Justos = Autonomia::Seguradoras::Justos
  Entrega = Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao
  # O que vem depois do pagamento, que o agente explica com as palavras dele (instrução 7.15).
  AVISOS = %w[email_da_justos app_com_telemetria vistoria_72h rastreador teste_80km].freeze
  # `{ "a": 1, "b": 2 }`: o botão de link só reconhece o endereço que é uma palavra separada por espaço (#3246).
  JSON_COM_ESPACO = Autonomia::Agents::Tools::Native::GerarPropostaSeguroViagem::JSON_COM_ESPACO

  TEXTO_RESUMO = 'O cliente ainda não confirmou o resumo, e nada foi enviado à Justos. Mande o resumo da proposta ' \
                 '(plano, parcelas com o total, início e e-mail) e chame de novo só depois do "sim" dele.'.freeze
  TEXTO_PARCELAS = 'Este plano não parcela nesse número de vezes, e nada foi enviado à Justos. Diga ao cliente o máximo ' \
                   'de parcelas (`max_parcelas`) e pergunte de novo.'.freeze
  TEXTO_CONTATO = 'O dado da proposta em `faltando` não veio ou veio fora da forma (e-mail com @ e sem espaço, telefone ' \
                  'com DDD, início hoje ou depois em AAAA-MM-DD), e nada foi enviado à Justos. Peça só esse dado ao ' \
                  'cliente e mande o resumo de novo.'.freeze
  TEXTO_CI = 'Esta proposta é de renovação, e a Justos pede o código CI da apólice atual, que a cotação não tem. Nada foi ' \
             'enviado à Justos. Peça a apólice atual (foto ou PDF) para tirar o código CI; com ele, cote de novo com ' \
             '`codigo_ci` e `manter_plano`.'.freeze
  TEXTO_JA_GERADA = 'A proposta deste carro já foi gerada, e a Justos não troca nem cancela proposta pela API: nada foi ' \
                    'enviado de novo. Não chame de novo. Diga ao cliente em uma frase que a equipe vai ajustar com ele e ' \
                    'passe a conversa para a equipe. A nota para a equipe já foi deixada.'.freeze
  TEXTO_EM_ANDAMENTO = 'Outra chamada está gerando a proposta desta cotação agora, e nada foi enviado de novo. Diga ao ' \
                       'cliente em uma frase que a proposta está saindo; na próxima mensagem dele, chame de novo com os ' \
                       'mesmos dados.'.freeze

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
          'description' => 'Início do seguro, AAAA-MM-DD; null = assim que o pagamento for confirmado.' },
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

  # PUT anual antes do convert; o PDF guardado do mesmo plano que ainda não saiu volta como cartão (T11 correção 3).
  def gerar(cotacao, proposta)
    gravado = SeguroAuto::Gravacao.gravar!(cliente: cliente, cotacao: cotacao, chave_do_plano: proposta.plano, com_pdf: false)
    delivery.trocar_cartao(Entrega.cartao(gravado[:cotacao])) if gravado[:pdf] && !Entrega.saiu?(gravado[:cotacao])
    resultado = SeguroAuto::EnvioDaPropostaAuto.new(cliente: cliente).enviar(gravado[:cotacao], proposta)
    depois_do_envio(resultado, cotacao)
  end

  def depois_do_envio(resultado, cotacao)
    case resultado.estado
    when :gerada then com_link(resultado.cotacao)
    when :ja_tinha then depois_da_proposta(resultado.cotacao, resultado.com_proposta)
    when :em_andamento then em_andamento
    when :gravacao_mudou then falhou(Justos::Cliente::Erro.new(Justos::Codigos::INDISPONIVEL))
    else SeguroAuto::FalhasDoAuto.tratar_proposta(resultado.erro, acao: self.class.slug, agent: agent, conversation: conversa,
                                                                  cotacao_id: cotacao.id)
    end
  end

  # A proposta já feita para este carro: o convert sem resposta certa, a mesma proposta de novo ou outra.
  def depois_da_proposta(cotacao, com_proposta)
    return convert_ja_tentado(com_proposta) if com_proposta.proposta.to_h['estado'] == 'enviando'
    return com_link(cotacao) if com_proposta.id == cotacao.id && com_proposta.proposta['chave'] == proposta_de(cotacao).chave

    ja_gerada(com_proposta)
  end

  # A proposta gerada com o link; sem ele (a chamada do link falhou antes), só pede o link e o guarda.
  def com_link(cotacao)
    guardada = cotacao.proposta.to_h
    return resposta(cotacao, guardada) if guardada['link'].present?

    link = cliente.link_do_app(cotacao.quote_id)
    lida = SeguroAuto::EnvioDaPropostaAuto.new(cliente: cliente).guardar_link(cotacao, link)
    resposta(lida, lida.proposta)
  end

  def resposta(cotacao, guardada)
    plano = cotacao.plano(guardada['plano']).to_h
    total = SeguroAuto::Proposta.total_da_faixa(plano, guardada['parcelas'])
    JSON.generate({ link_do_app: guardada['link'], plano: guardada['plano'], nome: plano['nome'], parcelas: guardada['parcelas'],
                    total: total && Autonomia::Agents::Tools::Native::SeguroViagem::Dinheiro.brl(total), avisos: AVISOS },
                  JSON_COM_ESPACO)
  end

  # As recusas por código literal, uma por método (o id da saída é `gerar_proposta_seguro_auto.rb#<método>#1`).
  def sem_resumo_confirmado
    recusar('resumo_nao_confirmado', TEXTO_RESUMO)
  end

  def parcelas_fora_da_faixa(maximo)
    recusar('parcelas_invalidas', JSON.generate({ instrucao: TEXTO_PARCELAS, faltando: ['parcelas'], max_parcelas: maximo }),
            faltando: ['parcelas'])
  end

  def contato_invalido(faltando)
    recusar('dados_da_cotacao_auto', JSON.generate({ instrucao: TEXTO_CONTATO, faltando: faltando }), faltando: faltando)
  end

  def sem_codigo_ci
    recusar('falta_codigo_ci', TEXTO_CI, faltando: ['codigo_ci'])
  end

  def ja_gerada(com_proposta)
    SeguroAuto::PropostaNoMesmoCarro.avisar_equipe(conversation: conversa, com_proposta: com_proposta)
    recusar('proposta_ja_gerada', TEXTO_JA_GERADA)
  end

  # O marcador de um convert sem resposta certa: nunca outro convert; a nota é a mesma do convert que falhou (a chave).
  def convert_ja_tentado(com_proposta)
    SeguroAuto::FalhasDoAuto.avisar_proposta_incerta(acao: self.class.slug, conversation: conversa, cotacao_id: com_proposta.id)
    recusar('proposta_auto_incerta', SeguroAuto::FalhasDoAuto::TEXTO_PROPOSTA_INCERTA)
  end

  def em_andamento
    recusar('proposta_auto_em_andamento', TEXTO_EM_ANDAMENTO)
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

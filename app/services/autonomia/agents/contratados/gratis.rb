# O PERÍODO GRÁTIS E A PAUSA DO AGENTE CONTRATADO (#3270). Os dias contam da PRIMEIRA contratação do modelo na conta,
# uma vez por conta: contratar de novo, apagar e recriar não reinicia.
#
# #3719: com o plano da conta (`Autonomia::PlanoDeAgente`), valem o preço, os dias, o começo e a liberação GRAVADOS
# nele. Sem plano (a conta que ainda não contratou, ou a que contratou antes da tarefa das contas atuais), vale a regra
# de antes: o preço e os dias de `preco_sem_plano` e o começo DERIVADO, o `created_at` do agente contratado mais antigo
# daquele modelo na conta, contando os apagados. Dá para confiar porque o agente só sai do banco pelo apagar lógico
# (`Agents::SoftDelete`, que deixa a linha com `deleted_at`), e a marca do modelo não muda depois de gravada
# (`Agents::Contratado`). O plano sem começo (liberado antes de contratar) também cai no derivado.
#
# Conta liberada (no plano, ou pela marca do super admin, `Contratados::Liberacao`) nunca pausa e não tem contagem.
# "Zero = sem cobrança", só enquanto zerado (#3719, decisões do Rodrigo de 12/12): o preço que vale para a conta em 0
# (o gravado no plano, ou, sem plano, o de `preco_sem_plano`) também é LIBERADO: sem contagem, sem pausa e sem janela
# de aceite, e a tela nunca mostra "R$ 0,00". Quando a instalação sai do 0, `PlanosDeAgente::SaidaDoZero` passa o plano
# 0 ao preço de agora, no save da configuração; aqui nada grava.
# Sem a liberação, passados os dias grátis, o agente fica PAUSADO: não responde aos clientes
# (`Operate.authorized_agent_inbox`), nada é apagado nem desligado no banco, e a Atribuição não muda. A liberação
# ligada, ele volta no turno seguinte.
#
# #3719 PR 3a: o Agente de Cotação usa a mesma regra, com a chave `agente_de_cotacao` (`chave_do`). Diferenças:
# - o começo é o primeiro agente `insurance_quote` da conta, apagados inclusive (decisão 3);
# - a liberação é o plano liberado OU a marca da Cotação do super admin (`Insurance::Config.account_enabled?`);
# - sem plano, os dias não contam: a conta que chega pela oferta sempre grava o plano antes de criar o agente, e a que
#   tem agente sem plano e sem marca é de antes da oferta. Ela nunca pausa no deploy (decisão 4).
#
# #3912: a Prospecção usa a mesma regra, com a chave `prospeccao`. Ela não tem agente:
# - o começo é o do plano (`gratis_desde`, gravado no "Quero testar grátis"; sem ele, a criação do plano);
# - a liberação é o plano liberado OU a marca da Prospecção do super admin (`Prospecting::Config.marca?`);
# - sem plano, os dias não contam: a conta que chega pela oferta grava o plano, e a que tem a marca é de antes dela;
# - a pausa (PR 3 do #3912) para só as buscas novas: o que já foi achado continua.
#
# #3719 PR 2: o aceite da cobrança (`Autonomia::AceiteDeAgente`, a última linha da conta e do modelo) muda o fim:
# - com o aceite, o agente não pausa: nos dias grátis segue GRATIS (os dias não se perdem) e depois fica PAGANDO;
# - com a parada, ele atende até `atende_ate` (o último dia grátis, ou o fim do mês pago) e depois pausa.
module Autonomia::Agents::Contratados::Gratis
  GRATIS = 'gratis'.freeze
  PAUSADO = 'pausado'.freeze
  LIBERADO = 'liberado'.freeze
  PAGANDO = 'pagando'.freeze

  # `situacao`: GRATIS, PAUSADO ou LIBERADO. `dias_restantes`: só no GRATIS. Enquanto a conta não contratou, os dias
  # inteiros do modelo. Depois, os dias do calendário que faltam até o último dia grátis, no fuso da conta.
  #
  # O último dia grátis é o dia do calendário `dias_gratis` depois do dia da primeira contratação, no fuso da conta, e
  # vale INTEIRO: contratou no dia D, a qualquer hora, o grátis vai até 23:59:59 do dia D+7 e a pausa começa à
  # meia-noite do dia seguinte. A pausa e a contagem saem da mesma data: 7 no dia em que contratou, 1 na véspera e 0 o
  # dia inteiro do último dia ("Hoje é o último dia grátis" é verdade até a meia-noite).
  # #3719 PR 2: `hoje` (no fuso da conta), `ultimo_dia_gratis` e a última linha do registro, separada em `aceite` (a
  # cobrança vale) e `parada` (atende até `atende_ate`). Fora do grátis e da pausa, sem essas datas.
  Estado = Data.define(:situacao, :dias_restantes, :hoje, :ultimo_dia_gratis, :aceite, :parada) do
    def initialize(situacao:, dias_restantes:, **datas)
      super(situacao: situacao, dias_restantes: dias_restantes, hoje: nil, ultimo_dia_gratis: nil, aceite: nil, parada: nil, **datas)
    end

    def pausado?
      situacao == PAUSADO
    end
  end

  COTACAO = Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO
  PROSPECCAO = Autonomia::PlanoDeAgente::PROSPECCAO

  module_function

  # -> a chave do plano do agente (o modelo do contratado, ou a Cotação), ou nil para quem não é cobrado.
  def chave_do(agent)
    return if agent.nil?
    return COTACAO if agent.agent_type == 'insurance_quote'

    agent.marca_do_contratado&.dig('modelo')
  end

  # -> o Estado do modelo `chave` na conta, em `agora`.
  def estado(account, chave, agora: Time.current, plano: Autonomia::PlanoDeAgente.de(account, chave))
    return Estado.new(situacao: LIBERADO, dias_restantes: nil) if liberado?(account, chave, plano)

    estado_sem_liberacao(account, chave, agora: agora, plano: plano)
  end

  # -> o Estado como se a conta não estivesse liberada: o de quem não é, e o que valeria ao tirar a liberação (a janela
  # do super admin diz isso antes de tirar, #3719 PR 5b).
  def estado_sem_liberacao(account, chave, agora: Time.current, plano: Autonomia::PlanoDeAgente.de(account, chave))
    comeco = comeco_de(account, chave, plano)
    preco = plano || preco_sem_plano(chave, comeco)
    return Estado.new(situacao: LIBERADO, dias_restantes: nil) if sem_cobranca?(preco)

    dias = preco.dias_gratis
    return Estado.new(situacao: GRATIS, dias_restantes: dias) if comeco.nil?

    fuso = fuso_da_conta(account)
    ultimo_dia = comeco.in_time_zone(fuso).to_date + dias
    # A última linha do registro só é lida aqui, depois da liberação: a conta liberada não paga a consulta a cada turno.
    estado_do_dia(agora.in_time_zone(fuso).to_date, ultimo_dia, Autonomia::AceiteDeAgente.ultima(account, chave))
  end

  # O estado de um dia do calendário (no fuso da conta), dado o último dia grátis e a última linha do registro.
  def estado_do_dia(hoje, ultimo_dia, ultima)
    datas = { hoje: hoje, ultimo_dia_gratis: ultimo_dia, aceite: (ultima if ultima&.aceitou?), parada: (ultima if ultima&.parou?) }
    return Estado.new(situacao: PAUSADO, dias_restantes: nil, **datas) if pausado_em?(hoje, ultimo_dia, ultima)
    return Estado.new(situacao: PAGANDO, dias_restantes: nil, **datas) if hoje > ultimo_dia

    Estado.new(situacao: GRATIS, dias_restantes: (ultimo_dia - hoje).to_i, **datas)
  end

  # Parou: pausa depois do último dia que atende. Aceitou: não pausa. Sem nenhum dos dois: pausa depois do último dia
  # grátis, como antes.
  def pausado_em?(hoje, ultimo_dia, ultima)
    return hoje > ultima.atende_ate if ultima&.parou?
    return false if ultima&.aceitou?

    hoje > ultimo_dia
  end

  # Liberado no plano OU pela marca do super admin. A marca segue valendo até a página do plano no super admin (PR 5):
  # é ela que o formulário da conta liga e desliga, e o formulário espelha a escolha no plano
  # (`Autonomia::ContratadosLiberados`). Na dúvida entre os dois, a conta não pausa.
  def liberado?(account, chave, plano)
    return true if plano&.liberado?
    return Autonomia::Insurance::Config.account_enabled?(account) if chave == COTACAO
    return Autonomia::Prospecting::Config.marca?(account) if chave == PROSPECCAO

    Autonomia::Agents::Contratados::Liberacao.liberado?(account, chave)
  end

  # Preço 0 = sem cobrança: a conta fica como liberada.
  def sem_cobranca?(preco)
    preco.preco_mensal_centavos.zero?
  end

  # Sem plano: quem ainda não contratou vê o preço e os dias da instalação (os que o plano grava se contratar agora);
  # quem contratou antes do plano existir segue com o padrão do código, o que a tela mostrava, até a tarefa das contas
  # atuais gravar o plano dele. Assim, mudar o preço da instalação nunca mexe nos dias de quem já começou.
  def preco_sem_plano(chave, comeco)
    comeco.nil? ? Autonomia::PrecosDosAgentes.de(chave) : Autonomia::PrecosDosAgentes.padrao_de(chave)
  end

  # A Cotação que começa pela oferta, ou pelo "Começar" do super admin (#3719 PR 3c), grava o plano sem começo quando a
  # conta não tem o agente: os dias contam do agente criado depois do plano. Um agente de antes, já apagado, não os gasta.
  def desde_do_plano(chave, plano)
    plano.created_at if chave == COTACAO
  end

  # O fuso da conta, com o mesmo leitor do CRM (sem fuso na conta: o padrão, America/Sao_Paulo).
  def fuso_da_conta(account)
    Crm::Timezone::Resolver.new(account: account).zone_or_default
  end

  # -> quando os dias grátis começaram (o primeiro agente do modelo na conta, apagados inclusive), ou nil. Com `desde`, só
  # os agentes criados a partir dele. A Prospecção não tem agente: o começo dela é só o do plano (`comeco_de`).
  def inicio(account, chave, desde: nil)
    return if chave == PROSPECCAO

    agentes = Autonomia::Agents::Agent.where(account_id: account.id)
    agentes = agentes.where(created_at: desde..) if desde
    agentes = if chave == COTACAO
                agentes.where(agent_type: 'insurance_quote')
              else
                agentes.where("config->'#{Autonomia::Agents::Contratados::MARCA}'->>'modelo' = ?", chave)
              end
    agentes.minimum(:created_at)
  end

  # -> o dia que `PlanoDeAgente#saiu_do_zero?` compara com o `gratis_desde`. Nos contratados, o primeiro agente do
  # modelo (o começo que todo caminho grava). A Cotação pode começar com um agente antigo na conta: a oferta e o
  # "Começar" do super admin gravam agora, e o plano das contas atuais grava o agente antigo (#3719 PR 3c). Para ela, a
  # régua é o próprio plano: o primeiro agente criado depois dele, ou a criação do plano. Assim, começar não parece
  # saída do 0, e a saída do 0 de verdade, gravada depois, continua aparecendo.
  def inicio_do_zero(account, chave, plano)
    return plano.created_at if chave == PROSPECCAO
    return inicio(account, chave) unless chave == COTACAO

    inicio(account, chave, desde: plano.created_at) || plano.created_at
  end

  # -> o começo dos dias grátis: o do plano, ou o primeiro agente do modelo. A Cotação sem plano não tem começo (fica
  # nos dias grátis, decisão 4): a conta de antes da oferta nunca pausa no deploy. A Prospecção (#3912) conta do plano:
  # o começo gravado, ou a criação dele (o plano liberado das contas atuais, que não grava começo); sem plano, não conta.
  def comeco_de(account, chave, plano)
    return plano.gratis_desde || plano.created_at if plano && chave == PROSPECCAO
    return plano.gratis_desde || inicio(account, chave, desde: desde_do_plano(chave, plano)) if plano

    inicio(account, chave) unless chave == COTACAO
  end

  # O agente cobrado está pausado agora? Quem não é cobrado (nem contratado, nem a Cotação) nunca está.
  def pausado?(agent, agora: Time.current)
    !pausado_desde(agent, agora: agora).nil?
  end

  # -> desde quando o agente está pausado (a meia-noite, no fuso da conta, do dia seguinte ao último dia grátis ou ao
  # último dia que a parada atende), ou nil se não está. A decisão 16 lê daqui: o que começou antes ainda é entregue.
  def pausado_desde(agent, agora: Time.current)
    chave = chave_do(agent)
    return if chave.nil?

    atual = estado(agent.account, chave, agora: agora)
    return unless atual.pausado?

    ultimo = atual.parada ? atual.parada.atende_ate : atual.ultimo_dia_gratis
    (ultimo + 1).in_time_zone(fuso_da_conta(agent.account))
  end

  # O preço e o estado, como as telas leem (o catálogo e a página do agente). Valor em centavos: quem formata é a tela.
  # Com plano, o preço gravado nele; sem plano, o de `preco_sem_plano`.
  # #3719 PR 2: as datas para a faixa (ISO, dia do calendário no fuso da conta): o último dia grátis, e do registro o
  # aceite (quem, quando, a partir de quando cobra) ou a parada (quem, quando, até quando atende).
  # `liberado_por` (só na conta liberada): 'liberacao' (super admin) ou 'preco_zero' (sem cobrança enquanto a instalação
  # estiver em 0), para a tela não prometer para sempre o que dura só enquanto zerado.
  # `saiu_do_zero`: o plano saiu do preço 0 (`PlanoDeAgente#saiu_do_zero?`, comparado com `inicio_do_zero`), para a
  # faixa dizer por que a cobrança começou.
  def para_tela(account, chave)
    plano = Autonomia::PlanoDeAgente.de(account, chave)
    comeco = inicio(account, chave)
    preco = plano || preco_sem_plano(chave, comeco)
    atual = estado(account, chave, plano: plano)
    { 'dias_gratis' => preco.dias_gratis, 'preco_mensal_centavos' => preco.preco_mensal_centavos,
      'moeda' => preco.moeda, 'situacao' => atual.situacao, 'dias_restantes' => atual.dias_restantes,
      'ultimo_dia_gratis' => atual.ultimo_dia_gratis&.iso8601,
      'aceite' => aceite_para_tela(account, chave, atual.aceite), 'parada' => registro_para_tela(atual.parada, 'atende_ate'),
      'liberado_por' => liberado_por(account, chave, plano, atual),
      'saiu_do_zero' => plano.present? && plano.saiu_do_zero?(inicio_do_zero(account, chave, plano), fuso_da_conta(account)) }
      .merge(senha_recusada_para_tela(account, chave))
  end

  # #3807: a Cotação com a senha do Aggilizador recusada agora. Antes do OK, o cartão da pausa já diz que só cobra quando
  # o agente voltar a cotar. Só aparece quando vale.
  def senha_recusada_para_tela(account, chave)
    return {} unless chave == COTACAO

    hoje = Time.current.in_time_zone(fuso_da_conta(account)).to_date
    Autonomia::Insurance::SenhaRecusada.cobra_desde(account, hoje, fuso: fuso_da_conta(account)).nil? ? { 'senha_recusada' => true } : {}
  end

  def liberado_por(account, chave, plano, atual)
    return unless atual.situacao == LIBERADO

    liberado?(account, chave, plano) ? 'liberacao' : 'preco_zero'
  end

  # #3807: o aceite com o primeiro dia cobrado de fato (`cobra_desde_do`). `espera_conexao`: o OK foi dado e a senha do
  # Aggilizador segue recusada; a faixa diz que a cobrança começa quando a conexão voltar, sem data.
  def aceite_para_tela(account, chave, aceite)
    return if aceite.nil?

    cobra = cobra_desde_do(account, chave, aceite)
    { 'por' => aceite.quem, 'em' => aceite.created_at.iso8601, 'cobra_desde' => cobra&.iso8601, 'espera_conexao' => cobra.nil? }
  end

  # -> o primeiro dia cobrado de fato pelo aceite. Na Cotação, a senha do Aggilizador recusada no dia em que a cobrança
  # começaria a leva ao dia em que o agente voltou a cotar, ou nil enquanto ela segue recusada (#3807, decisão 13). O
  # aceite gravado não muda.
  def cobra_desde_do(account, chave, aceite)
    return aceite.cobra_desde unless chave == COTACAO

    Autonomia::Insurance::SenhaRecusada.cobra_desde(account, aceite.cobra_desde, fuso: fuso_da_conta(account))
  end

  def registro_para_tela(linha, data)
    linha && { 'por' => linha.quem, 'em' => linha.created_at.iso8601, data => linha.public_send(data).iso8601 }
  end
end

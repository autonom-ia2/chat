require 'rails_helper'

# O mesmo pedido em duas conversas da mesma pessoa (#4085): dois cartões nunca viram dois envios.
RSpec.describe Autonomia::Guide::OutrasConversas do
  let(:conta) { create(:account) }
  let(:pessoa) { create(:user, account: conta, role: :administrator) }
  let(:caixa) { create(:inbox, account: conta, channel: create(:channel_sms, account: conta)) }
  let(:saidas) { [] }

  before do
    plataforma = instance_double(Autonomia::Guide::Acoes)
    allow(plataforma).to receive(:executar) do |_acao, dados|
      saidas << dados[:corpo].slice(:title, :scheduled_at).values.compact.join(' ')
      if dados[:corpo][:title]
        create(:campaign, account: conta, inbox: caixa, title: dados[:corpo][:title], scheduled_at: 1.day.from_now,
                          audience: dados[:corpo][:audience] || [{ type: 'Label', id: 1 }])
      end
      Autonomia::Guide::Acoes::Resultado.new(ok: true, mensagem: 'Pronto.')
    end
    allow(Autonomia::Guide::Acoes).to receive(:new).and_return(plataforma)
  end

  def campanha(titulo = 'Natal', hora: 'dia 25', inbox_id: caixa.id, nome: 'POST campaigns')
    { nome: nome, dados: { caminho: {}, corpo: { 'title' => titulo, 'inbox_id' => inbox_id, 'scheduled_at' => hora } },
      descricao: { frase: "#{titulo} #{hora}" } }
  end

  # A pergunta numa conversa nova, respondida com estas propostas.
  def propor(*acoes, quem: pessoa, onde: nil)
    onde ||= Autonomia::Guide::Conversa.create!(account: conta, user: quem, titulo: 'x')
    turno = Autonomia::Guide::Turno.abrir(conversa: onde, pedido_id: SecureRandom.uuid, pergunta: 'x', tela: 'home')
    Autonomia::Guide::Turno.concluir(turno.pedido_id, { text: 'O cartão está pronto.', available: true,
                                                        acao: Autonomia::Guide::FilaDeAcoes.montar(acoes) }, {})
    turno.reload
  end

  def pedido(turno) = { acao: turno.acao['nome'], dados: turno.acao['dados'].deep_symbolize_keys, pedido_id: turno.pedido_id }
  def confirmada(turno) = Autonomia::Guide::AcaoConfirmada.new(account: conta, user: pessoa, account_user: nil, pedido: pedido(turno))
  def tocar(turno) = confirmada(turno).perform
  def na_tela(turno) = Autonomia::Guide::Conversa.find(turno.conversation_id).para_tela['turnos']

  it 'a nova toma o lugar da antiga: só ela sai, e o toque na antiga leva à conversa nova', :aggregate_failures do
    antiga = propor(campanha)
    nova = propor(campanha(hora: 'dia 26'))

    expect(tocar(antiga).to_h).to include(estado: 'corrigida', conversa_id: nova.conversation_id)
    expect(saidas).to be_empty
    expect(na_tela(antiga).first.dig('acao', 'mudou')).to eq('conversa_id' => nova.conversation_id)
    tocar(nova)
    tocar(antiga)
    expect(saidas).to eq(['Natal dia 26'])
  end

  it 'as que esperavam atrás da antiga seguem na conversa dela', :aggregate_failures do
    antiga = propor(campanha, campanha('Aviso'))
    nova = propor(campanha)

    expect(na_tela(antiga).last).to include('acao_estado' => nil, 'acao' => hash_including('descricao' => { 'frase' => 'Aviso dia 25' }))
    expect(nova.acao).not_to include('fila', 'no_lugar_de')
  end

  it 'a que ainda esperava a vez some da fila de lá, sem deixar um cartão a mais', :aggregate_failures do
    antiga = propor(campanha('Aviso'), campanha)
    propor(campanha)

    expect(na_tela(antiga).size).to eq(1)
    expect(na_tela(antiga).first.dig('acao', 'fila', 'proximas')).to be_blank
  end

  it 'a antiga já confirmada: a nova chega parada, diz isso e leva à campanha que existe', :aggregate_failures do
    tocar(propor(campanha))
    nova = propor(campanha(hora: 'dia 26'))

    expect(nova.acao).to include('ja_foi' => true)
    expect(nova.acao['onde_ver']).to include('route_name' => 'campaigns_journey_result',
                                             'params' => { 'channel' => 'sms', 'campaignId' => conta.campaigns.last.display_id.to_s })
    expect(nova.resposta).to eq(I18n.t('autonomia.guide.ja_foi'))
    expect(saidas).to eq(['Natal dia 25'])
  end

  # A pessoa não deu nome: em cada conversa o Guia inventou um.
  describe 'a mesma campanha com outro nome' do
    let(:amanha) { 1.day.from_now.change(usec: 0) }

    def sem_nome(titulo, hora: amanha, mensagem: 'Sua renovação está chegando.', publico: 1)
      { nome: 'POST campaigns', descricao: { frase: titulo },
        dados: { caminho: {}, corpo: { title: titulo, inbox_id: caixa.id, message: mensagem, scheduled_at: hora.iso8601,
                                       audience: [{ type: 'Label', id: publico }] } } }
    end

    it 'a mesma mensagem, para as mesmas pessoas, na mesma hora: vale o cartão novo, e sai uma vez', :aggregate_failures do
      antiga = propor(sem_nome('Renovação'))
      nova = propor(sem_nome('Renovação por SMS', hora: amanha.utc, publico: '1'))
      expect(antiga.reload).to be_corrigida
      [antiga, nova].each { |turno| tocar(turno) }
      expect(saidas.size).to eq(1)
    end

    it 'o mesmo nome para outras pessoas é outra campanha, aberta ou já confirmada', :aggregate_failures do
      clientes = propor(sem_nome('Natal'))
      fornecedores = propor(sem_nome('Natal', publico: 2))
      expect(clientes.reload).not_to be_corrigida
      [clientes, fornecedores].each { |turno| tocar(turno) }
      expect(saidas.size).to eq(2)
      expect(propor(sem_nome('Natal', publico: 3)).acao).not_to have_key('ja_foi')
      expect(propor(sem_nome('Natal', publico: 2)).acao).to include('ja_foi' => true)
    end

    describe 'na mesma conversa, com a hora da primeira vencida' do
      let(:clientes) do
        propor(sem_nome('Natal')).tap do |turno|
          descricao = turno.acao['descricao'].to_h.merge('conserto' => { 'falta' => 'A hora passou.', 'agora' => true })
          turno.update!(acao: turno.acao.merge('descricao' => descricao))
        end
      end
      let(:da_fila) { clientes.conversa.turnos.reload.last }

      it 'para outras pessoas, a primeira vem depois da nova, com a mesma pergunta', :aggregate_failures do
        fornecedores = propor(sem_nome('Natal', publico: 2), onde: clientes.conversa)
        expect(fornecedores.acao).to include('no_lugar_de' => [clientes.pedido_id], 'fila' => { 'posicao' => 1, 'total' => 2 })
        expect(da_fila).to have_attributes(fila_de: fornecedores.pedido_id, acao: include('dados' => clientes.acao['dados']))
        expect(da_fila.acao.dig('descricao', 'conserto', 'agora')).to be(true)
        [clientes, fornecedores, da_fila].each { |turno| tocar(turno) }
        expect(saidas.size).to eq(2)
      end

      it 'corrigida a segunda, a primeira passa para trás dela', :aggregate_failures do
        propor(sem_nome('Natal', publico: 2), onde: clientes.conversa)
        corrigida = propor(sem_nome('Natal', publico: 2, hora: 2.days.from_now), onde: clientes.conversa)
        expect(da_fila).to have_attributes(fila_de: corrigida.pedido_id, acao: include('dados' => clientes.acao['dados']))
        [corrigida, da_fila].each { |turno| tocar(turno) }
        expect(saidas.size).to eq(2)
      end

      it 'para as mesmas, é a correção dela' do
        propor(sem_nome('Natal'), onde: clientes.conversa)
        expect([clientes.reload.corrigida?, da_fila.acao['fila']]).to eq([true, nil])
      end
    end

    describe 'na mesma conversa, mudada antes de a pessoa responder' do
      it 'o Guia disse que é mudança: a de antes dá lugar à nova, e sai uma vez', :aggregate_failures do
        antiga = propor(sem_nome('Natal'))
        nova = propor(sem_nome('Natal', hora: 2.days.from_now).merge(troca: antiga.pedido_id), onde: antiga.conversa)

        expect(nova.acao).to include('no_lugar_de' => [antiga.pedido_id])
        expect(tocar(antiga).estado).to eq('corrigida')
        tocar(nova)
        expect(saidas.size).to eq(1)
      end

      it 'sem isso, é mais um envio: ficam as duas, e cada uma sai uma vez', :aggregate_failures do
        antiga = propor(sem_nome('Natal'))
        nova = propor(sem_nome('Natal', hora: 2.days.from_now), onde: antiga.conversa)

        expect(antiga.reload.acao_estado).to be_nil
        [antiga, nova].each { |turno| tocar(turno) }
        expect(saidas.size).to eq(2)
      end

      it 'com duas abertas da mesma campanha, sai só a que mudou', :aggregate_failures do
        antiga = propor(sem_nome('Natal'), sem_nome('Natal', hora: 2.days.from_now))
        nova = propor(sem_nome('Natal', hora: 3.days.from_now).merge(troca: antiga.pedido_id), onde: antiga.conversa)
        outras = antiga.conversa.turnos.reload.reject { |turno| turno.id == antiga.id }

        expect(antiga.reload.acao_estado).to eq('cancelada')
        expect(outras.map(&:acao_estado)).to all(be_nil)
        expect(outras).to include(nova)
      end

      it 'o Guia só repetiu a segunda: a primeira continua' do
        segunda = sem_nome('Natal', hora: 2.days.from_now)
        antiga = propor(sem_nome('Natal'), segunda)
        propor(segunda, onde: antiga.conversa)
        expect(antiga.reload.acao_estado).to be_nil
      end

      it 'todos menos uma etiqueta, e depois só ela: as duas perguntam' do
        todos_menos = sem_nome('Natal').deep_merge(dados: { corpo: { audience: [{ type: 'AllContacts' }, { type: 'ExcludeLabel', id: 1 }] } })
        antiga = propor(todos_menos)
        propor(sem_nome('Natal', hora: 2.days.from_now), onde: antiga.conversa)
        expect(antiga.reload.acao_estado).to be_nil
      end
    end

    it 'a anotação que falha não impede o envio', :aggregate_failures do
      propor(sem_nome('Natal'))
      nova = propor(sem_nome('Natal'))
      allow(described_class).to receive(:new).and_raise(ActiveRecord::QueryCanceled)
      expect(tocar(nova).estado).to eq('feita')
      expect(saidas.size).to eq(1)
    end

    it 'já confirmada, chega parada, também com a conversa apagada', :aggregate_failures do
      antiga = propor(sem_nome('Renovação'))
      nova = propor(sem_nome('Renovação por SMS'))
      tocar(nova)
      expect(propor(sem_nome('Aviso de renovação')).acao).to include('ja_foi' => true)
      nova.conversa.destroy!
      expect(propor(sem_nome('Aviso de renovação'), onde: antiga.conversa).acao).to include('ja_foi' => true)
    end

    it 'mudou de hora na conversa apagada: o pedido igual ao confirmado chega parado' do
      propor(sem_nome('Renovação'))
      conversa = propor(sem_nome('Renovação por SMS')).conversa
      onze = sem_nome('Renovação por SMS', hora: amanha + 1.hour)
      nova = propor(onze, onde: conversa)
      tocar(nova)
      conversa.destroy!
      expect(propor(onze).acao).to include('ja_foi' => true)
    end

    # `corpo`: o que muda de um pedido para o outro. -> se o segundo toma o lugar do primeiro.
    def mesma?(nome, *corpos)
      primeiro, = corpos.map.with_index do |corpo, vez|
        propor({ nome: nome, descricao: { frase: 'x' }, dados: { caminho: {}, corpo: { title: "Nome #{vez}", inbox_id: caixa.id }.merge(corpo) } })
      end
      primeiro.reload.corrigida?
    end

    it 'com um modelo salvo, vale o modelo e o que o preenche, e não o texto que o Guia escreveu', :aggregate_failures do
      modelo = { template_params: { name: 'aviso', language: 'pt_BR' } }
      jornada = 'POST campaign_journey/campaigns'
      expect(mesma?('POST whatsapp_api_campaigns', { template_id: 7 }, { template_id: '7', message_body: 'Oi' })).to be(true)
      expect(mesma?('POST whatsapp_api_campaigns', { template_id: 8 }, { template_id: 9 })).to be(false)
      expect(mesma?('POST campaigns', modelo.merge(message: 'Oi'), modelo.merge(message: 'Olá'))).to be(true)
      expect(mesma?(jornada, modelo.merge(variable_defaults: { '1': 'Natal' }), modelo.merge(variable_defaults: { '1': 'Ano Novo' }))).to be(false)
      cupons = %w[DEZ VINTE].map { |cupom| { template_params: { name: 'cupom', processed_params: { buttons: [{ parameter: cupom }] } } } }
      expect(mesma?(jornada, *cupons)).to be(false)
    end

    it 'na jornada, o mesmo valor conta igual, venha como texto fixo ou como padrão, e vale mais que o do modelo' do
      fixo = { template_params: { name: 'x', processed_params: { header: { '1': 'Olá' } } },
               variable_bindings: { '1': { source: 'fixed', value: 'Natal' } }, variable_defaults: { 'header.1': 'Oi' } }
      padrao = { template_params: { name: 'x' }, variable_defaults: { '1': 'Natal', 'header.1': 'Oi' } }
      expect(mesma?('POST campaign_journey/campaigns', fixo, padrao)).to be(true)
    end

    it 'o modelo preenchido em lista: outro valor é outra campanha, e o mesmo valor solto é a mesma', :aggregate_failures do
      modelo = ->(valores) { { template_params: { name: 'x', processed_params: valores } } }
      expect(mesma?('POST campaigns', modelo.call(['10%']), modelo.call(['20%']))).to be(false)
      expect(mesma?('POST campaigns', modelo.call(['10%']), modelo.call({ '1': '10%' }))).to be(true)
    end

    it 'na jornada, a coluna do público conta igual pelos dois jeitos, e o botão parado não conta' do
      pela_coluna = { template_params: { name: 'x', processed_params: { buttons: [{ type: 'static' }] } },
                      variable_bindings: { '1': { source: 'column', value: 'Vencimento' } } }
      pelo_campo = { template_params: { name: 'x' }, variable_bindings: { '1': { source: 'field', value: 'publico.Vencimento' } } }
      expect(mesma?('POST campaign_journey/campaigns', pela_coluna, pelo_campo)).to be(true)
    end

    it 'a confirmada numa conversa apagada conta mesmo pelo cartão que ainda perguntava, e em todas as propostas seguintes', :aggregate_failures do
      aberta = propor(sem_nome('Renovação'))
      outra = propor(sem_nome('Aviso', mensagem: 'Outra.'))
      outra.update!(acao: aberta.acao)
      tocar(outra)
      outra.conversa.destroy!
      expect(propor(sem_nome('Aviso B')).acao).to include('ja_foi' => true)
      expect(propor(sem_nome('Aviso C')).acao).to include('ja_foi' => true)
    end

    it 'a original apagada depois de outra chegar parada: a seguinte também chega parada' do
      original = propor(sem_nome('Renovação'))
      tocar(original)
      propor(sem_nome('Aviso'))
      original.conversa.destroy!
      expect(propor(sem_nome('Aviso B')).acao).to include('ja_foi' => true)
    end

    it 'confirmou outra mensagem na conversa apagada: a primeira pergunta, e a confirmada chega parada', :aggregate_failures do
      propor(sem_nome('Renovação'))
      conversa = propor(sem_nome('Renovação por SMS')).conversa
      tocar(propor(sem_nome('Renovação por SMS', mensagem: 'Outra.'), onde: conversa))
      conversa.destroy!
      expect(propor(sem_nome('Aviso')).acao).not_to have_key('ja_foi')
      expect(propor(sem_nome('Aviso B', mensagem: 'Outra.')).acao).to include('ja_foi' => true)
    end

    it 'confirmada com um espaço a mais no nome, ainda é achada com a conversa apagada' do
      propor(sem_nome('Renovação'))
      nova = propor(sem_nome('Renovação por SMS '))
      tocar(nova)
      nova.conversa.destroy!
      expect(propor(sem_nome('Aviso')).acao).to include('ja_foi' => true)
    end

    it 'o público em texto é o mesmo da lista; o convite de outra página do site é outro', :aggregate_failures do
      publico = [{ type: 'Label', id: 1 }]
      corpos = [publico.to_json, publico].map { |audience| { message_body: 'Oi', audience: audience } }
      expect(mesma?('POST whatsapp_api_campaigns', *corpos)).to be(true)
      paginas = %w[precos contato].map { |pagina| { message: 'Precisa de ajuda?', trigger_rules: { url: "https://x.com/#{pagina}" } } }
      expect(mesma?('POST campaigns', *paginas)).to be(false)
    end

    it 'a hora é a que o cartão mostrou, no fuso da conta', :aggregate_failures do
      com_hora = ->(titulo, hora) { sem_nome(titulo).tap { |acao| acao[:descricao][:marcada] = { ate: hora.iso8601 } } }
      antiga = propor(com_hora.call('Renovação', amanha))
      propor(com_hora.call('Lembrete', amanha + 1.hour))
      expect(antiga.reload).not_to be_corrigida
      propor(sem_nome('Aviso', hora: amanha))
      expect(antiga.reload).to be_corrigida
    end

    it 'com outra hora, outra mensagem ou outro público, é outra campanha', :aggregate_failures do
      antiga = propor(sem_nome('Renovação'))
      propor(sem_nome('Lembrete', hora: amanha + 7.days))
      propor(sem_nome('Aniversário', mensagem: 'Parabéns!'))
      propor(sem_nome('Clientes novos', publico: 2))
      expect(antiga.reload).not_to be_corrigida
      expect(antiga.acao_estado).to be_nil
    end
  end

  it 'as duas já confirmadas: a fala conta das duas' do
    tocar(propor(campanha))
    tocar(propor(campanha('Páscoa')))

    expect(propor(campanha, campanha('Páscoa')).resposta).to eq(I18n.t('autonomia.guide.ja_foram'))
  end

  it 'a campanha confirmada foi apagada: pedir de novo é um pedido novo' do
    tocar(propor(campanha))
    conta.campaigns.destroy_all

    expect(propor(campanha).acao).not_to have_key('ja_foi')
  end

  # O cartão antigo convidava a pedir de novo, e o que a pessoa já tinha confirmado saía outra vez.
  it 'confirmou na conversa nova e a apagou: a antiga leva à campanha, e pedir de novo chega parado', :aggregate_failures do
    antiga = propor(campanha)
    nova = propor(campanha)
    tocar(nova)
    nova.conversa.destroy!
    tela = hash_including('route_name' => 'campaigns_journey_result')

    expect(tocar(antiga).to_h).to include(estado: 'corrigida', conversa_id: nil, tela: tela)
    expect(na_tela(antiga).first.dig('acao', 'mudou')).to match('onde_ver' => tela)
    expect(propor(campanha, onde: antiga.conversa).acao).to include('ja_foi' => true, 'onde_ver' => tela)
    expect(propor(campanha).acao).to include('ja_foi' => true)
    expect(saidas.size).to eq(1)
  end

  it 'com outra de mesmo nome feita por um colega, leva à que a pessoa confirmou' do
    tocar(propor(campanha))
    dela = conta.campaigns.last
    travel_to(1.minute.from_now) { create(:campaign, account: conta, inbox: caixa, title: 'Natal', audience: [{ type: 'Label', id: 1 }]) }

    expect(propor(campanha).acao.dig('onde_ver', 'params', 'campaignId')).to eq(dela.display_id.to_s)
  end

  it 'apagada a conversa do meio, a primeira ainda sabe o que foi confirmado na última' do
    antiga = propor(campanha)
    do_meio = propor(campanha)
    ultima = propor(campanha)
    do_meio.conversa.destroy!
    tocar(ultima)
    ultima.conversa.destroy!

    expect(propor(campanha, onde: antiga.conversa).acao).to include('ja_foi' => true)
  end

  it 'o "Mandar outra vez" que falhou não faz esquecer a que já saiu' do
    antiga = propor(campanha)
    nova = propor(campanha)
    tocar(nova)
    nova.conversa.destroy!
    de_novo = propor(campanha)
    allow(Autonomia::Guide::Acoes).to receive(:new).and_return(
      instance_double(Autonomia::Guide::Acoes, executar: Autonomia::Guide::Acoes::Resultado.new(ok: false, mensagem: 'Não deu.'))
    )
    travel_to(1.minute.from_now) { tocar(de_novo) }
    de_novo.conversa.destroy!

    expect(propor(campanha, onde: antiga.conversa).acao).to include('ja_foi' => true)
  end

  it 'apagou a conversa nova sem confirmar: a campanha de um colega não vale por ela', :aggregate_failures do
    antiga = propor(campanha)
    propor(campanha).conversa.destroy!
    create(:campaign, account: conta, inbox: caixa, title: 'Natal', audience: [{ type: 'Label', id: 1 }])

    expect(na_tela(antiga).first.dig('acao', 'mudou')).to eq({})
    expect(propor(campanha).acao).not_to have_key('ja_foi')
  end

  it 'o que só muda um registro pergunta de novo: mandar agora a agendada, e desligar outra vez', :aggregate_failures do
    email = 'POST email_campaigns/campaigns/:id/'
    id = create(:email_campaign, account: conta).id.to_s
    muda = ->(nome, corpo) { { nome: nome, dados: { caminho: { 'id' => id }, corpo: corpo }, descricao: { frase: 'x' } } }
    [["#{email}schedule", { 'scheduled_at' => 'dia 25' }], ['POST autonomia/automacoes/:id/desligar', {}],
     ['POST relacionamentos/etiqueta', { 'etiqueta' => 'vip' }]].each do |nome, corpo|
      tocar(propor(muda.call(nome, corpo)))
      expect(propor(muda.call(nome, corpo)).acao).not_to have_key('ja_foi')
    end
    expect(propor(muda.call("#{email}send_now", {})).acao).not_to have_key('ja_foi')
  end

  describe 'o que não é campanha' do
    let(:etiqueta) { { nome: 'POST labels', dados: { caminho: {}, corpo: { 'title' => 'vip' } }, descricao: { frase: 'Criar vip' } } }

    it 'criou, apagou e pediu de novo em outra conversa: pergunta normalmente, e faz', :aggregate_failures do
      tocar(propor(etiqueta))
      nova = travel(1.minute) { propor(etiqueta) }
      expect(nova.acao).not_to have_key('ja_foi')
      expect(tocar(nova).estado).to eq('feita')
    end

    it 'confirmou enquanto o Guia preparava a outra: chega parada', :aggregate_failures do
      antiga = propor(etiqueta)
      conversa = Autonomia::Guide::Conversa.create!(account: conta, user: pessoa, titulo: 'x')
      nova = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'x', tela: 'home')
      travel(1.second) { tocar(antiga) }
      Autonomia::Guide::Turno.concluir(nova.pedido_id, { text: 'Pronto.', available: true,
                                                         acao: Autonomia::Guide::FilaDeAcoes.montar([etiqueta]) }, {})
      expect(nova.reload.acao).to include('ja_foi' => true)
      expect(saidas.size).to eq(1)
    end
  end

  it 'a confirmada há dias, que já saiu, não segura a de mesmo nome' do
    travel_to(8.days.ago) { tocar(propor(campanha)) }

    expect(propor(campanha).acao).not_to have_key('ja_foi')
  end

  it 'depois do "Não", o botão que ficou no cartão antigo também não manda', :aggregate_failures do
    [nil, :mesma].each do |onde|
      antiga = propor(campanha(onde.to_s.presence || 'Natal'))
      confirmada(antiga).recusar
      propor(campanha(onde.to_s.presence || 'Natal'), onde: (antiga.conversa if onde))

      expect(tocar(antiga).estado).to eq('corrigida')
    end
    expect(saidas).to be_empty
  end

  it 'a mesma campanha, por outro caminho, é a mesma' do
    antiga = propor(campanha)
    propor(campanha(nome: 'POST campaign_journey/campaigns'))

    expect(antiga.reload).to be_corrigida
  end

  it 'outra campanha, outra caixa e outra pessoa não mexem na antiga', :aggregate_failures do
    antiga = propor(campanha)
    novas = [propor(campanha('Páscoa')), propor(campanha(inbox_id: 0)), propor(campanha, quem: create(:user, account: conta, role: :administrator))]

    expect(antiga.reload.acao_estado).to be_nil
    expect(antiga).not_to be_corrigida
    expect(novas.map(&:acao)).to all(satisfy { |acao| !acao.key?('ja_foi') })
  end

  it 'trocada duas vezes, leva à última; apagada a conversa dela, diz sem levar', :aggregate_failures do
    antiga = propor(campanha)
    propor(campanha)
    ultima = propor(campanha)

    expect(tocar(antiga).conversa_id).to eq(ultima.conversation_id)
    ultima.conversa.destroy!
    expect(tocar(antiga).to_h).to include(estado: 'corrigida', conversa_id: nil)
    expect(na_tela(antiga).first.dig('acao', 'mudou')).to eq({})
  end

  describe 'o erro no meio da troca' do
    def falhar(vezes)
      faltam = vezes
      allow(Autonomia::Guide::TrocaNaFila).to receive(:no_desfecho).and_wrap_original do |metodo, *args|
        raise ActiveRecord::LockWaitTimeout if (faltam -= 1) >= 0

        metodo.call(*args)
      end
    end

    it 'grava na segunda vez, sem a pessoa perceber', :aggregate_failures do
      antiga = propor(campanha)
      falhar(1)

      expect(propor(campanha).acao).to be_present
      expect(antiga.reload).to be_corrigida
    end

    it 'falhou de novo: nada fica pela metade, e o cartão antigo continua valendo', :aggregate_failures do
      antiga = propor(campanha)
      falhar(2)

      expect(propor(campanha).acao).to be_nil
      expect(tocar(antiga).estado).to eq('feita')
      expect(saidas.size).to eq(1)
    end
  end
end

require 'rails_helper'

# #4085: o cartão é só da ideia do Guia. A pessoa responde tocando ou escrevendo, e a mesma coisa é feita uma vez só.
RSpec.describe Autonomia::Guide::CartoesAbertos do
  let(:conta) { create(:account) }
  let(:admin) { create(:user, account: conta, role: :administrator) }
  let(:conversa) { Autonomia::Guide::Conversa.create!(account: conta, user: admin, titulo: 'etiquetas') }
  let(:etiqueta) { conta.labels.create!(title: 'antiga') }
  let(:apagar) { 'DELETE labels/:id' }

  # Um turno novo da conversa, com a etiqueta já lida.
  def turno_novo(conversa_dele = conversa)
    turno = Autonomia::Guide::Turno.abrir(conversa: conversa_dele, pedido_id: SecureRandom.uuid, pergunta: 'e aí?', tela: 'home')
    contexto = Autonomia::Guide::Contexto.new(account: conta, user: admin, turno_id: turno.id)
    [turno, contexto.tap { |novo| novo.lido({ id: etiqueta.id }.to_json) }]
  end

  def usar(ferramenta, contexto, acao: apagar, caminho: { id: etiqueta.id }, corpo: {})
    params = { 'acao' => acao, 'descricao' => 'Apagar a etiqueta antiga.', 'caminho_json' => caminho.to_json, 'corpo_json' => corpo.to_json }
    ferramenta.new(agent: nil, params: params, operador: contexto).call
  end

  def fazer(contexto, **) = usar(Autonomia::Agents::Tools::Native::GuiaExecucao, contexto, **)

  # O Guia teve a ideia, e a resposta foi para a tela. -> [turno, o `acao` que a tela recebe]
  def oferecer(conversa_dele = conversa, **)
    turno, contexto = turno_novo(conversa_dele)
    usar(Autonomia::Agents::Tools::Native::GuiaAcao, contexto, **)
    [turno, Autonomia::Guide::Turno.concluir(turno.pedido_id, { text: 'Quer que eu apague?', available: true, acao: contexto.proposta }, {})]
  end

  def tocar(turno)
    pedido = { pedido_id: turno.pedido_id, acao: turno.acao['nome'], dados: turno.acao['dados'].deep_symbolize_keys }
    Autonomia::Guide::AcaoConfirmada.new(account: conta, user: admin, account_user: nil, pedido: pedido).perform
  end

  it 'a ideia vira cartão, e nada é feito', :aggregate_failures do
    turno, = oferecer

    expect(turno.reload.acao).to include('nome' => apagar)
    expect(turno.acao_estado).to be_nil
    expect(conta.labels.exists?(etiqueta.id)).to be(true)
  end

  it 'o "sim" escrito faz na hora, e o cartão para de perguntar', :aggregate_failures do
    turno, = oferecer
    _outro, contexto = turno_novo
    fazer(contexto)

    expect(conta.labels.exists?(etiqueta.id)).to be(false)
    expect(turno.reload).to have_attributes(acao_estado: 'cancelada', acao: include('respondida' => true))
    expect(contexto.cartoes_respondidos).to eq([turno.pedido_id])
  end

  it 'o toque atrasado, depois do "sim" escrito, não faz de novo', :aggregate_failures do
    criar = { acao: 'POST labels', caminho: {}, corpo: { title: 'vip' } }
    turno, = oferecer(**criar)
    _outro, contexto = turno_novo
    fazer(contexto, **criar)
    conta.labels.find_by!(title: 'vip').destroy!

    expect(tocar(turno.reload).estado).to eq('cancelada')
    expect(conta.labels.exists?(title: 'vip')).to be(false)
  end

  it 'a ideia repetida toma o lugar da de antes, e só o toque no cartão que vale faz', :aggregate_failures do
    antiga, = oferecer
    nova, acao = oferecer

    expect(acao[:no_lugar_de]).to eq([antiga.pedido_id])
    expect(antiga.reload.acao).to include('respondida' => true)
    expect(tocar(antiga).estado).to eq('cancelada')
    expect(conta.labels.exists?(etiqueta.id)).to be(true)

    expect(tocar(nova.reload).estado).to eq('feita')
    expect(conta.labels.exists?(etiqueta.id)).to be(false)
  end

  it 'disse "Não" e depois mudou de ideia por escrito: o "Sim" daquele cartão não faz de novo', :aggregate_failures do
    turno, = oferecer
    turno.reload.update!(acao_estado: 'cancelada')
    _outro, contexto = turno_novo
    fazer(contexto)

    expect(contexto.cartoes_respondidos).to eq([turno.pedido_id])
    expect(turno.reload).to be_respondida
  end

  it 'não deu certo: o recusado volta a ser o recusado', :aggregate_failures do
    turno, = oferecer
    turno.reload.update!(acao_estado: 'cancelada')
    etiqueta.destroy!
    fazer(turno_novo.last)

    expect(turno.reload.acao_estado).to eq('cancelada')
    expect(turno).not_to be_respondida
  end

  it 'a mensagem pedida não fecha a ideia de outra mensagem ao mesmo cliente' do
    cliente = create(:conversation, account: conta)
    mandar = 'POST conversations/:conversation_id/messages'
    dados = { caminho: { conversation_id: cliente.display_id }, corpo: { content: 'Orçamento' } }
    orcamento, = oferecer
    orcamento.reload.update!(acao: orcamento.acao.merge('nome' => mandar, 'dados' => dados))
    cartoes = described_class.new(turno_novo.first, acao: mandar, dados: dados.merge(corpo: { content: 'Endereço' }))
    cartoes.respondidos { Autonomia::Guide::Acoes::Resultado.new(ok: true) }

    expect(orcamento.reload.acao_estado).to be_nil
  end

  it 'não deu certo: o cartão volta a perguntar', :aggregate_failures do
    turno, = oferecer
    _outro, contexto = turno_novo
    etiqueta.destroy!
    fazer(contexto)

    expect(turno.reload.acao_estado).to be_nil
    expect(turno.acao).not_to have_key('respondida')
    expect(contexto.cartoes_respondidos).to eq([])
  end

  it 'a ação caiu no meio com um erro: o cartão também volta a perguntar', :aggregate_failures do
    turno, = oferecer
    cartoes = described_class.new(turno_novo.first, acao: apagar, dados: { caminho: { id: etiqueta.id } })

    expect { cartoes.respondidos { raise 'caiu' } }.to raise_error('caiu')
    expect(turno.reload.acao_estado).to be_nil
  end

  it 'sem saber se foi feito, o cartão não pergunta de novo: o toque poderia repetir', :aggregate_failures do
    turno, = oferecer
    incerto = Autonomia::Guide::Acoes::Resultado.new(ok: false, incerto: true)
    cartoes = described_class.new(turno_novo.first, acao: apagar, dados: { caminho: { id: etiqueta.id } })

    expect(cartoes.respondidos { incerto }).to eq([incerto, [turno.pedido_id]])
    expect(turno.reload.acao_estado).to eq('cancelada')
  end

  # A pessoa escreveu "sim" e, enquanto o Guia lia, tocou no botão: um pedido só.
  it 'o toque que chegou enquanto o Guia lia a resposta escrita vale, e ele não faz de novo', :aggregate_failures do
    criar = { acao: 'POST labels', caminho: {}, corpo: { title: 'vip' } }
    turno, = oferecer(**criar)
    _outro, contexto = turno_novo
    travel(1.second) { expect(tocar(turno.reload).estado).to eq('feita') }
    conta.labels.find_by!(title: 'vip').destroy!

    expect(fazer(contexto, **criar)).to start_with('Não executei: a pessoa acabou de tocar')
    expect(conta.labels.exists?(title: 'vip')).to be(false)

    # Era outra, além daquela: avisado uma vez, o Guia insiste e faz.
    fazer(contexto, **criar)
    expect(conta.labels.exists?(title: 'vip')).to be(true)
  end

  it 'o que ela já via feito e pediu outra vez é outro pedido' do
    criar = { acao: 'POST labels', caminho: {}, corpo: { title: 'vip' } }
    turno, = oferecer(**criar)
    tocar(turno.reload)
    conta.labels.find_by!(title: 'vip').destroy!

    travel(1.minute) { fazer(turno_novo.last, **criar) }

    expect(conta.labels.exists?(title: 'vip')).to be(true)
  end

  describe 'qual cartão é o da mesma coisa' do
    def fechados(caminho: {}, corpo: {}, acao: apagar)
      described_class.new(turno_novo.first, acao: acao, dados: { caminho: caminho, corpo: corpo }).fechar_pedidos
    end

    it 'outro registro ou outra ação não fecham', :aggregate_failures do
      turno, = oferecer

      expect(fechados(caminho: { id: etiqueta.id + 1 })).to eq([])
      expect(fechados(caminho: { id: etiqueta.id }, acao: 'PATCH labels/:id')).to eq([])
      expect(fechados(caminho: { 'id' => etiqueta.id.to_s })).to eq([turno.pedido_id])
    end

    it 'vale o cartão que ficou em outra conversa da pessoa, e não o de outra pessoa', :aggregate_failures do
      turno, = oferecer(Autonomia::Guide::Conversa.create!(account: conta, user: admin, titulo: 'outra'))
      colega = create(:user, account: conta, role: :administrator)
      do_colega, = oferecer(Autonomia::Guide::Conversa.create!(account: conta, user: colega, titulo: 'dele'))

      expect(fechados(caminho: { id: etiqueta.id })).to eq([turno.pedido_id])
      expect(do_colega.reload.acao_estado).to be_nil
    end

    it 'no que ainda não existe, o nome diz qual é: duas etiquetas são duas' do
      _vip, ouro = %w[vip ouro].map { |titulo| oferecer(acao: 'POST labels', caminho: {}, corpo: { title: titulo }).first }

      expect(fechados(corpo: { label: { title: 'ouro', color: '#112233' } }, acao: 'POST labels')).to eq([ouro.pedido_id])
    end

    it 'no mesmo registro, outro valor do mesmo campo é o mesmo pedido, e outro campo não', :aggregate_failures do
      mudar = 'PATCH labels/:id'
      cor, = oferecer(acao: mudar, corpo: { color: '#112233' })

      expect(fechados(caminho: { id: etiqueta.id }, corpo: { description: 'Clientes' }, acao: mudar)).to eq([])
      expect(fechados(caminho: { id: etiqueta.id }, corpo: { color: '#445566' }, acao: mudar)).to eq([cor.pedido_id])
    end

    it 'em outra conversa, a ideia diferente para o mesmo registro é outro assunto' do
      mudar = 'PATCH labels/:id'
      oferecer(Autonomia::Guide::Conversa.create!(account: conta, user: admin, titulo: 'outra'), acao: mudar, corpo: { color: '#112233' })

      expect(fechados(caminho: { id: etiqueta.id }, corpo: { color: '#445566' }, acao: mudar)).to eq([])
    end

    it 'o que a pessoa já tocou não muda' do
      oferecer.first.update!(acao_estado: 'comecou')

      expect(fechados(caminho: { id: etiqueta.id })).to eq([])
    end
  end

  # Guardados até 25/12/2026, quando o cartão que dava lugar a outro tinha outra marca.
  describe 'o cartão marcado do jeito de antes' do
    it 'aparece respondido, e o toque nele não faz nada', :aggregate_failures do
      turno, = oferecer
      turno.reload.update!(diagnostico: { 'corrigida_em' => 'pedido' })

      expect(turno.para_tela).to include('acao_estado' => 'cancelada', 'acao' => include('respondida' => true))
      expect(tocar(turno).estado).to eq('cancelada')
      expect(conta.labels.exists?(etiqueta.id)).to be(true)
    end

    it 'o que deu lugar a outro antes de a pessoa ver não aparece' do
      turno, = oferecer
      turno.reload.update!(acao_estado: 'cancelada', diagnostico: { 'trocada' => true })

      expect(Autonomia::Guide::Conversa.find(conversa.id).para_tela['turnos']).to eq([])
    end
  end
end

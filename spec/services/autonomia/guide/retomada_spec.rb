require 'rails_helper'

# O pedido ao Guia que sobrevive a um deploy no meio da resposta (#4083, 1.5).
RSpec.describe Autonomia::Guide::Retomada do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:conversa) { Autonomia::Guide::Conversa.create!(account: conta, user: admin, titulo: 'etiquetas') }
  let(:pedido) { Autonomia::Guide::Pedido.abrir(account: conta, user: admin) }
  let!(:turno) { Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: pedido, pergunta: 'cria a etiqueta vip', tela: 'home') }
  let(:pergunta) do
    { 'account_id' => conta.id, 'user_id' => admin.id, 'mensagem' => 'cria a etiqueta vip', 'historico' => [], 'tela' => 'home',
      'locale' => 'pt_BR' }
  end

  # O Redis de teste não volta entre os exemplos: um pedido aberto por outro exemplo não pode entrar na conta deste.
  before do
    Redis::Alfred.delete(described_class::ABERTOS)
    allow(described_class).to receive(:sleep)
  end

  def guia(texto: 'Criei.', &agir)
    allow(Autonomia::Guide::Chat).to receive(:new) do |**kwargs|
      instance_double(Autonomia::Guide::Chat).tap do |chat|
        allow(chat).to receive(:perform) do
          agir&.call(kwargs)
          Autonomia::Guide::Chat::Result.new(text: texto, available: true)
        end
      end
    end
  end

  def rodar = Autonomia::Guide::ChatJob.perform_now(pedido, pergunta)

  # O Sidekiq interrompe a thread com uma exceção que não é StandardError.
  def cair_no_meio(&antes)
    guia do |kwargs|
      antes&.call(kwargs)
      raise Interrupt
    end
    expect { rodar }.to raise_error(Interrupt)
  end

  def lido = Autonomia::Guide::Pedido.ler(pedido, account: conta, user: admin)

  def contexto = Autonomia::Guide::Contexto.new(account: conta, user: admin, turno_id: turno.id, pedido_id: pedido)

  def criar_etiqueta(titulo, guia: contexto)
    guia.executar('POST labels', { caminho: {}, corpo: { title: titulo }, descricao: "Criei a etiqueta #{titulo}." })
  end

  def descrever(etiqueta, texto)
    contexto.executar('PATCH labels/:id', { caminho: { id: etiqueta.id }, corpo: { description: texto }, descricao: "Pus #{texto}." })
  end

  describe 'o deploy no meio da resposta' do
    before { described_class.guardar(pedido, pergunta) }

    it 'o job que volta para a fila responde, e a tela segue esperando até lá', :aggregate_failures do
      cair_no_meio
      expect(lido['status']).to eq('pending')

      guia(texto: 'Agora sim.')
      rodar

      expect(lido).to include('status' => 'done', 'text' => 'Agora sim.')
      expect(turno.reload).to have_attributes(status: 'done', resposta: 'Agora sim.')
    end

    it 'o que já foi feito não se repete, e o desfazer continua um só', :aggregate_failures do
      cair_no_meio { criar_etiqueta('vip') }

      retomado = contexto
      expect(retomado.bloco_da_retomada).to include('JÁ FEITO: Criei a etiqueta vip.')
      expect(criar_etiqueta('vip', guia: retomado).ok).to be(true)
      expect(criar_etiqueta('ouro', guia: retomado).ok).to be(true)

      expect(conta.labels.pluck(:title)).to contain_exactly('vip', 'ouro')
      expect(retomado.execucao).to eq(turno.reload.execucao)
      expect(retomado.execucao.resumo['passos'].pluck('frase')).to eq(['Criei a etiqueta vip.', 'Criei a etiqueta ouro.'])
      expect(retomado.leu?(conta.labels.find_by(title: 'vip').id)).to be(true)
    end

    # Dizer "feito" sem rodar deixaria o registro no valor do passo seguinte.
    it 'a alteração repetida roda de novo', :aggregate_failures do
      etiqueta = conta.labels.create!(title: 'vip')
      cair_no_meio { %w[primeira segunda].each { |texto| descrever(etiqueta, texto) } }

      descrever(etiqueta, 'primeira')

      expect(etiqueta.reload.description).to eq('primeira')
    end

    it 'o passo interrompido no meio não aparece como feito, e o modelo sabe que precisa conferir', :aggregate_failures do
      execucao = Autonomia::Guide::Execucao.abrir(account: conta, user: admin)
      execucao.comecar_passo(acao: 'POST labels', frase: 'Criei a etiqueta vip.', marca: 'x')
      turno.update!(execution_id: execucao.id)

      expect(contexto.bloco_da_retomada).to include('NÃO SE SABE SE TERMINOU: Criei a etiqueta vip.')
      expect(turno.reload.execucao_para_tela).to be_nil
    end

    it 'os mesmos dados em outra ordem são a mesma ação' do
      marcas = [{ title: 'vip', color: '#fff' }, { color: '#fff', title: 'vip' }].map do |corpo|
        Autonomia::Guide::AndamentoAnterior.marca('POST labels', { caminho: {}, corpo: corpo })
      end

      expect(marcas.uniq.size).to eq(1)
    end

    # O envio deu erro depois de o trabalho entrar na fila: o turno está em falha, e ninguém respondeu ainda.
    it 'a falha do envio não vira a resposta do Guia, nem se ele cair na primeira tentativa' do
      Autonomia::Guide::Turno.falhar(pedido, {})
      cair_no_meio
      guia(texto: 'Aqui está.')
      rodar

      expect(lido).to include('status' => 'done', 'text' => 'Aqui está.')
    end

    it 'um erro depois de fechar o pedido não apaga a pergunta seguinte' do
      nova = SecureRandom.uuid
      Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: nova, pergunta: 'e mais uma', tela: 'home')
      guia { Autonomia::Guide::Pedido.acrescentar(pedido, account: conta, user: admin, nova: nova, mensagem: 'e mais uma') }
      allow(Autonomia::Guide::Pedido).to receive(:limpar_filas).and_wrap_original do |original, *args|
        original.call(*args)
        raise Redis::TimeoutError
      end
      rodar

      expect(lido).to include('status' => 'done', 'seguinte' => nova)
    end

    it 'a resposta que já estava gravada sai como está, sem perguntar ao modelo de novo', :aggregate_failures do
      Autonomia::Guide::Turno.concluir(pedido, { text: 'Você tem 48.', available: true }, {})
      expect(Autonomia::Guide::Chat).not_to receive(:new)

      rodar

      expect(lido).to include('status' => 'done', 'text' => 'Você tem 48.')
    end

    # #4085 — cada ação que espera o toque tem o próprio turno; a resposta guardada tem que trazer todas.
    it 'a resposta que já estava gravada traz todas as ações que esperam o toque', :aggregate_failures do
      propostas = %w[vip ouro].map do |nome|
        { nome: 'DELETE labels/:id', dados: { descricao: nome, caminho: { id: nome } }, descricao: { frase: nome } }
      end
      Autonomia::Guide::Turno.concluir(pedido, { text: '', available: true, acao: Autonomia::Guide::FilaDeAcoes.montar(propostas) }, {})

      rodar

      expect(lido['acao']['descricao']['frase']).to eq('vip')
      expect(lido['acao']['fila']['proximas'].map { |proxima| proxima['descricao']['frase'] }).to eq(['ouro'])
      expect(conversa.turnos.count).to eq(2)
    end

    # #4085 — a hora marcada passa enquanto o pedido espera a retomada: nada sai, e o toque pergunta de novo.
    it 'a campanha guardada que perdeu a hora espera o toque, e ele não a manda', :aggregate_failures do
      acao = { nome: 'POST campaigns', dados: { caminho: {}, corpo: { title: 'Natal', scheduled_at: 5.minutes.from_now.iso8601 } },
               descricao: { frase: 'Mandar às 10h.', marcada: { ate: 5.minutes.from_now.iso8601, depois: '', frase: 'Mandar agora.' } } }
      Autonomia::Guide::Turno.concluir(pedido, { text: '', available: true, acao: Autonomia::Guide::FilaDeAcoes.montar([acao]) }, {})
      expect(Autonomia::Guide::Acoes).not_to receive(:new)

      travel 10.minutes do
        rodar

        expect(lido['acao']['descricao']['frase']).to eq('Mandar às 10h.')
        toque = Autonomia::Guide::AcaoConfirmada.new(account: conta, user: admin, account_user: conta.account_users.first,
                                                     pedido: { acao: acao[:nome], dados: acao[:dados], pedido_id: pedido })
        desfecho = I18n.with_locale(:pt_BR) { toque.perform }
        expect(desfecho.estado).to eq('hora_passou')
        expect(desfecho.descricao['conserto']).to include('rotulo' => 'Escolher outra hora', 'mesmo_assim' => 'Mandar agora')
      end
    end

    it 'a mensagem que o Guia tinha lido na tentativa que caiu volta para ele ler, na ordem' do
      cair_no_meio do
        %w[primeira segunda].each do |texto|
          Autonomia::Guide::Pedido.acrescentar(pedido, account: conta, user: admin, nova: SecureRandom.uuid, mensagem: texto)
        end
        Autonomia::Guide::Pedido.ler_juntas(pedido)
      end
      lidas = nil
      guia { lidas = contexto.mensagens_novas[:textos] }

      rodar

      expect(lidas).to eq(%w[primeira segunda])
    end

    # O worker cai depois de mandar a pergunta seguinte para a fila e antes de fechar este pedido.
    it 'a mensagem do fim do turno não se perde nem anda duas vezes', :aggregate_failures do
      nova = SecureRandom.uuid
      Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: nova, pergunta: 'e mais uma', tela: 'home')
      guia { Autonomia::Guide::Pedido.acrescentar(pedido, account: conta, user: admin, nova: nova, mensagem: 'e mais uma') }
      allow(Autonomia::Guide::Pedido).to receive(:concluir).and_raise(Interrupt)

      expect do
        expect { rodar }.to raise_error(Interrupt)
        allow(Autonomia::Guide::Pedido).to receive(:concluir).and_call_original
        rodar
      end.to have_enqueued_job(Autonomia::Guide::ChatJob).with(nova, anything).once

      expect(lido).to include('status' => 'done', 'text' => 'Criei.', 'seguinte' => nova, 'tardias' => [nova])
    end

    # O que a pessoa escreve entre as duas tentativas entra na pergunta que já anda, em vez de abrir outro Guia.
    it 'a mensagem escrita durante a queda entra na pergunta seguinte que já anda', :aggregate_failures do
      primeira, segunda = Array.new(2) { SecureRandom.uuid }
      escrever = lambda do |nova, texto, **junto|
        Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: nova, pergunta: texto, tela: 'home')
        Autonomia::Guide::Pedido.acrescentar(pedido, account: conta, user: admin, nova: nova, mensagem: texto, **junto)
      end
      guia { escrever.call(primeira, 'e mais uma') }
      allow(Autonomia::Guide::Pedido).to receive(:concluir).and_raise(Interrupt)
      expect { rodar }.to raise_error(Interrupt)
      allow(Autonomia::Guide::Pedido).to receive(:concluir).and_call_original
      escrever.call(segunda, 'usa este logo', arquivos: ['foto-1'], onde: { 'tela' => 'inbox_list' })

      expect { rodar }.not_to have_enqueued_job(Autonomia::Guide::ChatJob)

      expect(lido).to include('seguinte' => primeira, 'tardias' => [primeira, segunda])
      expect(Autonomia::Guide::Pedido.juntas(primeira))
        .to eq([{ 'id' => segunda, 'texto' => 'usa este logo', 'arquivos' => ['foto-1'], 'onde' => { 'tela' => 'inbox_list' } }])
    end

    it 'a mensagem que não conseguiu entrar na pergunta que já anda vira pergunta própria' do
      primeira, segunda = Array.new(2) { SecureRandom.uuid }
      guia
      [primeira, segunda].each do |nova|
        Autonomia::Guide::Pedido.acrescentar(pedido, account: conta, user: admin, nova: nova, mensagem: nova)
      end
      described_class.guardar(primeira, pergunta)
      allow(Autonomia::Guide::Pedido).to receive(:acrescentar).and_raise(Redis::CannotConnectError)

      expect { rodar }.to have_enqueued_job(Autonomia::Guide::ChatJob).with(segunda, hash_including('mensagem' => segunda)).once
    end

    it 'a mensagem que entrou na pergunta que já anda, com o Redis caindo na resposta, não abre outra', :aggregate_failures do
      primeira, segunda = Array.new(2) { SecureRandom.uuid }
      guia
      [primeira, segunda].each do |nova|
        Autonomia::Guide::Pedido.acrescentar(pedido, account: conta, user: admin, nova: nova, mensagem: nova)
      end
      described_class.guardar(primeira, pergunta)
      Autonomia::Guide::Pedido.abrir(account: conta, user: admin, id: primeira)
      allow(Autonomia::Guide::Pedido).to receive(:acrescentar).and_wrap_original do |original, *args, **dados|
        original.call(*args, **dados)
        raise Redis::TimeoutError
      end

      expect { rodar }.not_to have_enqueued_job(Autonomia::Guide::ChatJob)
      expect(Autonomia::Guide::Pedido.juntas(primeira).pluck('id')).to eq([segunda])
    end

    it 'a tela não descarta o andamento da retomada como antigo' do
      Autonomia::Guide::Pedido.anotar_andamento(pedido, { 'rodada' => 4, 'texto' => 'Você' })

      expect(Autonomia::Guide::Pedido.rodada_de_partida(pedido)).to be > 4
    end
  end

  # Na dúvida, não repetir: o retorno marcado manda mensagem ao cliente na hora dele, e dois retornos são duas mensagens.
  describe 'a queda no meio de algo que chega ao cliente' do
    let(:quando) { 1.day.from_now.iso8601 }
    let(:card) do
      funil, etapa = create_crm_pipeline(account: conta, user: admin)
      conta.crm_cards.create!(pipeline: funil, stage: etapa, title: 'Rita')
    end
    let(:nao_deu) { I18n.t('autonomia.guide.sem_confirmar.nao_deu', locale: :pt_BR) }
    let(:nao_repetir) { Autonomia::Guide::AndamentoAnterior::NaoRepetir }

    around { |exemplo| with_modified_env(CRM_KANBAN_ENABLED: 'true') { exemplo.run } }

    before { described_class.guardar(pedido, pergunta) }

    def marcar_retorno(titulo = 'Ligar para a Rita', guia: contexto)
      corpo = { follow_up: { card_id: card.id, title: titulo, due_at: quando, timezone: 'UTC' } }
      guia.executar('POST crm/follow_ups', { caminho: {}, corpo: corpo, descricao: 'Marquei o retorno da Rita.' })
    end

    # O retorno já está gravado, e o processo cai antes de alguém anotar.
    def cair_antes_de_anotar
      allow(Autonomia::Guide::Diario).to receive(:persistir).and_raise(Interrupt)
      cair_no_meio { marcar_retorno }
      allow(Autonomia::Guide::Diario).to receive(:persistir).and_call_original
    end

    # O passo começou, e o banco não mostra o retorno.
    def cair_sem_registro
      allow(Autonomia::Guide::Diario).to receive(:gravando).and_raise(Interrupt)
      cair_no_meio { marcar_retorno }
      allow(Autonomia::Guide::Diario).to receive(:gravando).and_call_original
    end

    it 'gravado e não anotado: o banco mostra que foi feito, sem repetir e com o desfazer', :aggregate_failures do
      cair_antes_de_anotar
      retomado = contexto
      retorno = conta.crm_follow_ups.sole

      expect(retomado.bloco_da_retomada).to include('JÁ FEITO: Marquei o retorno da Rita.')
      expect(marcar_retorno(guia: retomado)).to have_attributes(ok: true, registro: retorno.id)
      expect(conta.crm_follow_ups.count).to eq(1)
      execucao = turno.reload.execucao
      expect(execucao.passos.pluck('ok', 'registro')).to eq([[true, retorno.id]])
      expect(execucao.mudancas.pluck(:record_type, :record_id, :operacao)).to eq([['Crm::FollowUp', retorno.id, 'create']])
      expect(card.reload.next_follow_up_at).to be_present

      Autonomia::Guide::Desfazer.new(execucao: execucao, user: admin).perform
      expect(conta.crm_follow_ups.count).to eq(0)
      expect(card.reload.next_follow_up_at).to be_nil
    end

    it 'o retorno que também adia a conversa continua na dúvida: só ele gravado não diz que ela foi adiada' do
      execucao = Autonomia::Guide::Execucao.abrir(account: conta, user: admin)
      execucao.comecar_passo(acao: 'POST crm/follow_ups', frase: 'Adiei a conversa.')
      retorno = Crm::FollowUp.new(id: 1, automation_mode: :snooze_conversation)

      Autonomia::Guide::RegistroDoPasso.nasceu(execucao, 0, retorno)

      expect(execucao.reload.passos.first).not_to have_key('criado')
    end

    it 'gravado e sem tempo para recomeçar: a pessoa lê que foi feito', :aggregate_failures do
      cair_antes_de_anotar
      Redis::Alfred.zadd(described_class::ABERTOS, 21.minutes.ago.to_f, pedido)

      rodar

      expect(lido['status']).to eq('done')
      expect(lido['text']).to start_with(I18n.t('autonomia.guide.resposta_do_feito.feito', locale: :pt_BR))
      expect(lido['text']).to include('Marquei o retorno da Rita.')
      expect(lido['text']).not_to include(nao_deu)
    end

    it 'a plataforma caiu depois de gravar: conta como feito, anotado uma vez só', :aggregate_failures do
      allow_any_instance_of(Autonomia::Guide::Acoes).to receive(:executar).and_wrap_original do |original, *argumentos| # rubocop:disable RSpec/AnyInstance
        original.call(*argumentos)
        Autonomia::Guide::Acoes::Resultado.new(ok: false, incerto: true, mensagem: 'Não consegui.')
      end

      expect(marcar_retorno.ok).to be(true)
      expect(conta.crm_follow_ups.count).to eq(1)
      expect(turno.reload.execucao.mudancas.where(record_type: 'Crm::FollowUp', operacao: 'create').count).to eq(1)
    end

    it 'o retorno igual, que a pessoa marcou à mão depois da queda, não responde pelo do Guia', :aggregate_failures do
      cair_sem_registro
      conta.crm_follow_ups.create!(card: card, created_by: admin, title: 'Ligar para a Rita', due_at: 3.days.from_now)

      expect(contexto.bloco_da_retomada).to include('NÃO SE SABE SE TERMINOU: Marquei o retorno da Rita.')
      expect(turno.reload.execucao.mudancas.count).to eq(0)
    end

    it 'sem registro no banco: não faz de novo, nem com outras palavras, e a pessoa lê que não deu para saber', :aggregate_failures do
      cair_sem_registro
      recusas = []
      guia(texto: 'Vi o card da Rita.') do
        ['Ligar para a Rita', 'Retornar a ligação'].each do |titulo|
          marcar_retorno(titulo)
        rescue nao_repetir => e
          recusas << e.message
        end
      end
      rodar

      expect(recusas).to match([include('Não repita'), include('Não repita')])
      expect(conta.crm_follow_ups.count).to eq(0)
      expect(lido).to include('status' => 'done', 'text' => start_with("Vi o card da Rita.\n\n#{nao_deu}"))
      expect(lido['text']).to include('Marquei o retorno da Rita.')
      expect(lido['navigations'].first).to include('route_name' => 'crm_kanban_index', 'query' => { 'card_id' => card.id.to_s })
      expect(turno.reload.resposta).to eq(lido['text'])
      expect(turno.execucao.passos.pluck('ok')).to eq([nil])
    end

    it 'dois clientes na dúvida: um botão para cada, antes dos que o modelo sugeriu, sem repetir', :aggregate_failures do
      contatos = %w[Rita Marcos].map { |nome| create(:contact, account: conta, name: nome) }
      passos = [contatos.first, contatos.last, contatos.first].map do |contato|
        { 'acao' => 'POST contacts/:contact_id/notes', 'frase' => 'Anotei.', 'ok' => nil, 'alvo' => { 'contact_id' => [contato.id.to_s] } }
      end
      turno.update!(execucao: Autonomia::Guide::Execucao.abrir(account: conta, user: admin).tap { |execucao| execucao.update!(passos: passos) })
      do_modelo = [{ route_name: 'contacts_edit', params: { contactId: contatos.first.id } }, { route_name: 'labels_list', params: {} }]
      resposta = Autonomia::Guide::Chat::Result.new(text: 'Vi.', navigations: do_modelo, available: true)

      feita = I18n.with_locale(:pt_BR) { Autonomia::Guide::SemConfirmar.new(turno).na_resposta(resposta) }

      expect(feita.navigations.pluck('botao')).to eq(['Ver o contato Rita', 'Ver o contato Marcos', nil])
      expect(feita.text).to include('Toque abaixo para ver.')
    end

    it 'sem tempo para recomeçar: em vez de "Tentar de novo", a pessoa lê que não deu para saber', :aggregate_failures do
      cair_sem_registro
      Redis::Alfred.zadd(described_class::ABERTOS, 21.minutes.ago.to_f, pedido)

      rodar

      expect(lido).to include('status' => 'done', 'text' => start_with(nao_deu))
      expect(lido['navigations'].first).to include('route_name' => 'crm_kanban_index')
      expect(turno.reload.status).to eq('done')
      expect(conta.crm_follow_ups.count).to eq(0)
    end

    it 'o pedido que venceu também não oferece "Tentar de novo"' do
      cair_sem_registro

      described_class.vencido(pedido)

      expect(turno.reload).to have_attributes(status: 'done', resposta: include('Marquei o retorno da Rita.'))
    end

    it 'feito e anotado: outro texto para o mesmo card é lembrado uma vez, e o que for outro pedido segue', :aggregate_failures do
      cair_no_meio { marcar_retorno }
      retomado = contexto

      expect { marcar_retorno('Mandar a proposta', guia: retomado) }.to raise_error(nao_repetir, include('já fez isto'))
      expect(marcar_retorno(guia: retomado).ok).to be(true)
      expect(conta.crm_follow_ups.count).to eq(1)

      expect(marcar_retorno('Mandar a proposta', guia: retomado).ok).to be(true)
      expect(conta.crm_follow_ups.count).to eq(2)
    end

    it 'o mesmo card, agora dito com o contato, é o mesmo cliente', :aggregate_failures do
      cair_sem_registro
      corpo = { follow_up: { card_id: card.id, contact_id: 7, title: 'Outro texto', due_at: quando, timezone: 'UTC' } }

      expect { contexto.executar('POST crm/follow_ups', { caminho: {}, corpo: corpo, descricao: 'Marquei.' }) }.to raise_error(nao_repetir)
      expect(conta.crm_follow_ups.count).to eq(0)
    end

    # O Guia leu a mensagem do meio, fez, e o pedido acabou sem resposta dele: ela segue como a pergunta seguinte.
    it 'a mensagem do meio que virou a pergunta seguinte também não repete; quem pede depois de ler o aviso, sim', :aggregate_failures do
      abrir = lambda do |texto|
        SecureRandom.uuid.tap { |id| Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: id, pergunta: texto, tela: 'home') }
      end
      do_pedido = lambda do |id|
        Autonomia::Guide::Contexto.new(account: conta, user: admin, pedido_id: id, turno_id: Autonomia::Guide::Turno.find_by(pedido_id: id).id)
      end
      do_meio = abrir.call('marca também o retorno da Rita')
      cair_sem_registro

      expect { marcar_retorno('Ligar', guia: do_pedido.call(do_meio)) }.to raise_error(nao_repetir, include('resposta anterior'))
      expect(conta.crm_follow_ups.count).to eq(0)

      travel 1.minute do
        expect(marcar_retorno(guia: do_pedido.call(abrir.call('não foi feito, marca de novo'))).ok).to be(true)
      end
      expect(conta.crm_follow_ups.count).to eq(1)
    end

    it 'mover o card não se repete, e a etapa fica onde o pedido deixou', :aggregate_failures do
      depois = create_crm_stage(account: conta, pipeline: card.pipeline, name: 'Proposta')
      mover = lambda do |guia|
        guia.executar('POST crm/cards/:id/move', { caminho: { id: card.id }, corpo: { stage_id: depois.id }, descricao: 'Movi.' })
      end
      cair_no_meio { mover.call(contexto) }
      expect(Crm::Cards::Mover).not_to receive(:new)

      expect(mover.call(contexto).ok).to be(true)
      expect(card.reload.stage).to eq(depois)
    end

    it 'sem queda, a plataforma que falha no meio também não é chamada duas vezes', :aggregate_failures do
      vezes = 0
      allow_any_instance_of(Autonomia::Guide::Acoes).to receive(:executar) do # rubocop:disable RSpec/AnyInstance
        vezes += 1
        Autonomia::Guide::Acoes::Resultado.new(ok: false, incerto: true, mensagem: 'Não consegui.')
      end
      guia = contexto

      2.times { expect { marcar_retorno(guia: guia) }.to raise_error(nao_repetir) }

      expect(vezes).to eq(1)
      expect(turno.reload.execucao.passos.pluck('ok')).to eq([nil])
    end
  end

  # Um worker parado além do fôlego da vez: outro já assumiu o pedido.
  describe 'quem perdeu a vez' do
    def passar_a_vez = Redis::Alfred.set(described_class.chave(pedido, :vez), 'outro', ex: 45)

    after { Redis::Alfred.delete(described_class.chave(pedido, :vez)) }

    it 'larga o pedido antes de mexer na conta, sem gravar desfecho', :aggregate_failures do
      guia do
        passar_a_vez
        criar_etiqueta('vip')
      end

      rodar

      expect(conta.labels.count).to eq(0)
      expect(lido['status']).to eq('pending')
      expect(turno.reload.status).to eq('pending')
    end

    it 'sem o Redis para dizer de quem é a vez, a ação não roda' do
      described_class.com_vez(pedido) do
        allow(Redis::Alfred).to receive(:get).and_raise(Redis::CannotConnectError)
        expect { described_class.conferir_vez! }.to raise_error(Redis::CannotConnectError)
        expect { described_class.conferir_vez_do_desfecho! }.not_to raise_error
        allow(Redis::Alfred).to receive(:get).and_call_original
      end
    end

    it 'não renova nem solta a vez de quem assumiu', :aggregate_failures do
      described_class.com_vez(pedido) do
        passar_a_vez
        Redis::Alfred.expire(described_class.chave(pedido, :vez), 5)
        described_class.renovar(pedido, 'quem perdeu')
      end

      expect(Redis::Alfred.get(described_class.chave(pedido, :vez))).to eq('outro')
      expect(Redis::Alfred.ttl(described_class.chave(pedido, :vez))).to be <= 5
    end
  end

  # O erro solta a vez só depois de gravado: o job repetido que espera por ela encontra o pedido encerrado.
  it 'a falha é gravada ainda com a vez' do
    com_a_vez = nil
    guia { raise StandardError, 'caiu' }
    allow(Autonomia::Guide::Pedido).to receive(:falhar).and_wrap_original do |original, *args|
      com_a_vez = Redis::Alfred.exists?(described_class.chave(pedido, :vez))
      original.call(*args)
    end

    rodar

    expect(com_a_vez).to be(true)
  end

  it 'a falha ao esquecer o pedido não segura a resposta', :aggregate_failures do
    described_class.guardar(pedido, pergunta)
    allow(Redis::Alfred).to receive(:delete).and_call_original
    allow(Redis::Alfred).to receive(:delete).with(described_class.chave(pedido, :pergunta)).and_raise(Redis::CannotConnectError)
    allow(Autonomia::Guide::AoVivo).to receive(:avisar_fim)

    Autonomia::Guide::Pedido.concluir(pedido, { text: 'Criei.' })

    expect(Autonomia::Guide::AoVivo).to have_received(:avisar_fim)
    expect(Autonomia::Guide::Pedido.ler(pedido, account: conta, user: admin)).to include('status' => 'done', 'text' => 'Criei.')
  end

  describe 'o vigia' do
    def aberto_ha(tempo)
      described_class.guardar(pedido, pergunta)
      Redis::Alfred.zadd(described_class::ABERTOS, tempo.ago.to_f, pedido)
    end

    def vigiar = Autonomia::Guide::PedidosVigiaJob.perform_now

    it 'põe de volta na fila, uma vez, o pedido cujo processo morreu', :aggregate_failures do
      aberto_ha(2.minutes)
      described_class.contar_tentativa(pedido)

      expect { 2.times { vigiar } }.to have_enqueued_job(Autonomia::Guide::ChatJob).with(pedido, pergunta).once
    end

    # O Guia só lê as falas do histórico com as chaves em que elas entraram na fila.
    it 'devolve a conversa junto com o pedido' do
      com_historico = pergunta.merge('historico' => [{ role: 'user', content: 'quantas etiquetas?' }])
      described_class.guardar(pedido, com_historico)
      Redis::Alfred.zadd(described_class::ABERTOS, 2.minutes.ago.to_f, pedido)
      described_class.contar_tentativa(pedido)

      expect { vigiar }.to have_enqueued_job(Autonomia::Guide::ChatJob).with(pedido, com_historico)
    end

    it 'não mexe no pedido que alguém está respondendo, nem no que acabou de entrar na fila', :aggregate_failures do
      aberto_ha(2.minutes)
      expect { vigiar }.not_to have_enqueued_job(Autonomia::Guide::ChatJob)

      guia { expect { vigiar }.not_to have_enqueued_job(Autonomia::Guide::ChatJob) }
      rodar
      expect { vigiar }.not_to have_enqueued_job(Autonomia::Guide::ChatJob)
    end

    it 'conhece o pedido que chegou da versão de antes do deploy' do
      cair_no_meio

      expect(described_class.aberto?(pedido)).to be(true)
    end

    it 'a fila que não aceitou o job não perde a pergunta', :aggregate_failures do
      allow(Autonomia::Guide::ChatJob).to receive(:perform_later).and_raise(Redis::CannotConnectError)

      expect { Autonomia::Guide::ChatJob.enfileirar(pedido, pergunta) }.not_to raise_error
      expect(described_class.aberto?(pedido)).to be(true)
    end

    it 'o job que se perdeu na fila também volta' do
      aberto_ha(5.5.minutes)

      expect { vigiar }.to have_enqueued_job(Autonomia::Guide::ChatJob).with(pedido, pergunta)
    end

    it 'sem tempo para recomeçar, a pessoa recebe o aviso com o que já foi feito', :aggregate_failures do
      aberto_ha(21.minutes)
      cair_no_meio { criar_etiqueta('vip') }
      expect(Autonomia::Guide::Chat).to have_received(:new).once

      perform_enqueued_jobs(only: Autonomia::Guide::ChatJob) { vigiar }

      expect(Autonomia::Guide::Chat).to have_received(:new).once
      expect(lido['status']).to eq('failed')
      expect(lido['execucao']['passos'].pluck('frase')).to eq(['Criei a etiqueta vip.'])
      expect(turno.reload.status).to eq('failed')
    end

    it 'o pedido que venceu sem resposta deixa de ser espera ao reabrir a conversa' do
      aberto_ha(61.minutes)
      Redis::Alfred.delete(described_class.chave(pedido, :pergunta))

      vigiar

      expect(turno.reload.status).to eq('failed')
    end
  end

  it 'dois jobs do mesmo pedido: só um responde' do
    vezes = 0
    guia do
      vezes += 1
      Autonomia::Guide::ChatJob.perform_now(pedido, pergunta) if vezes == 1
    end
    rodar
    rodar

    expect(vezes).to eq(1)
  end
end

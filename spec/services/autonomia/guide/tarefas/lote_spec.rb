require 'rails_helper'

# O lote de uma tarefa longa (#936): 25 itens por vez, com o diário, a pausa de segurança depois do
# primeiro, as pausas automáticas, a retomada sem repetir e o "Desfazer tudo".
RSpec.describe Autonomia::Guide::Tarefas::Lote do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let!(:contatos) { contatos_em_maiusculas!(conta, 60) }
  let(:tarefa) { comecar!(planejar!(conta, admin, receita_de_nomes)) }

  before do
    simular_ia_do_cliente!
    limpar_semaforo!
  end

  def classificar
    { 'pergunta' => 'Está em maiúsculas?', 'agir_quando' => ['sim'],
      'opcoes' => [{ 'chave' => 'sim', 'descricao' => 'sim' }, { 'chave' => 'nao', 'descricao' => 'não' }] }
  end

  def nomes
    Contact.where(id: contatos.map(&:id)).order(:id).pluck(:name)
  end

  # `rodar_lote!` põe a tarefa para andar na marra: sem conferir o estado depois de cada lote, uma pausa passaria batida.
  def rodar_sem_parar!
    while tarefa.reload.itens.pendentes.exists?
      rodar_lote!(tarefa)
      expect(tarefa.reload.status).to be_in(%w[rodando concluida])
      break if tarefa.status == 'pausada'
    end
  end

  # AC-TL5 — depois do 1º lote de 25, para e mostra o que mudou por tabela e os jobs na fila.
  describe 'a pausa de segurança' do
    it 'para depois do primeiro lote, com as contagens', :aggregate_failures do
      expect(rodar_lote!(tarefa)).to eq(described_class::PARAR)

      tarefa.reload
      expect(tarefa.status).to eq('aguardando_ok_canario')
      expect(tarefa.feitos).to eq(25)
      expect(tarefa.canario['tabelas']).to eq('contacts' => 25)
      expect(tarefa.canario['jobs']).to be_a(Hash)
      expect(tarefa.canario['jobs'].values.sum).to be_positive
      expect(nomes.first(25)).to all(start_with('Cliente Numero'))
      expect(nomes.last(35)).to all(start_with('CLIENTE NUMERO'))
    end

    it 'sem Seguir, nada mais roda' do
      rodar_lote!(tarefa)
      Autonomia::Guide::TarefaJob.perform_now(tarefa.id)

      expect(nomes.last(35)).to all(start_with('CLIENTE NUMERO'))
    end

    it 'com Seguir, anda até o fim, cada lote uma execução com task_id', :aggregate_failures do
      rodar_lote!(tarefa)
      tarefa.reload.mudar!('seguir')
      2.times { rodar_lote!(tarefa) }
      expect(rodar_lote!(tarefa)).to eq(described_class::PARAR)

      expect(tarefa.reload.status).to eq('concluida')
      expect(nomes).to all(start_with('Cliente Numero'))
      expect(Autonomia::Guide::Execucao.where(task_id: tarefa.id).count).to eq(3)
      expect(Autonomia::Guide::Mudanca.joins(:execucao).where(autonomia_guide_executions: { task_id: tarefa.id }).count).to eq(60)
    end
  end

  # #4085: desfazer só uma parte do que não volta enganaria a pessoa.
  it 'faz em lote a ação sem desfazer, e não anota mudança nenhuma', :aggregate_failures do
    apagar = comecar!(planejar!(conta, admin, receita_de_nomes('acao' => 'DELETE contacts/:id', 'corpo' => {})))
    rodar_lote!(apagar)

    expect(Contact.where(id: contatos.map(&:id)).count).to eq(35)
    expect(Autonomia::Guide::Mudanca.joins(:execucao).where(autonomia_guide_executions: { task_id: apagar.id })).to be_empty
    expect(apagar.reload.para_tela).to include('desfazivel' => false, 'desfazer_ate' => nil)
  end

  # AC-TL3 — a receita mudou depois do OK: o próximo lote não roda.
  it 'falha com o motivo quando a receita muda depois do OK', :aggregate_failures do
    tarefa.update!(receita: tarefa.receita.merge('corpo' => { 'name' => 'TROCADO' }))

    expect(rodar_lote!(tarefa)).to eq(described_class::PARAR)
    expect(tarefa.reload.status).to eq('falhou')
    expect(tarefa.para_tela['motivo']).to eq(I18n.t('autonomia.guide.tarefa.motivo.receita_mudou'))
    expect(nomes).to all(start_with('CLIENTE NUMERO'))
  end

  # AC-TL6 — o processo morre no meio do lote 3; a vigia retoma e ninguém é feito duas vezes.
  it 'retoma o lote que morreu no meio sem repetir item nem mudança', :aggregate_failures do
    rodar_lote!(tarefa)
    tarefa.reload.mudar!('seguir')
    rodar_lote!(tarefa)

    vez = 0
    acoes = Autonomia::Guide::Acoes
    allow_any_instance_of(acoes).to receive(:executar).and_wrap_original do |original, *argumentos| # rubocop:disable RSpec/AnyInstance
      vez += 1
      raise Sidekiq::Shutdown if vez == 4

      original.call(*argumentos)
    end
    expect { rodar_lote!(tarefa) }.to raise_error(Sidekiq::Shutdown)
    expect(tarefa.reload.status).to eq('rodando')

    travel 4.minutes do
      expect { Autonomia::Guide::TarefasVigiaJob.perform_now }.to have_enqueued_job(Autonomia::Guide::TarefaJob).with(tarefa.id)
      Autonomia::Guide::TarefaJob.perform_now(tarefa.id)
    end

    expect(tarefa.reload.status).to eq('concluida')
    expect(tarefa.itens.group(:status).count).to eq('feito' => 60)
    mudancas = Autonomia::Guide::Mudanca.joins(:execucao).where(autonomia_guide_executions: { task_id: tarefa.id })
    expect(mudancas.group(:record_id).count.values).to all(eq(1))
    expect(mudancas.count).to eq(60)
  end

  # #4083 — criar de novo poderia chegar duas vezes ao cliente.
  describe 'o que cria e caiu no meio não se repete, e os outros seguem' do
    let(:das_notas) do
      notas = receita_de_nomes('acao' => 'POST contacts/:contact_id/notes', 'caminho' => { 'contact_id' => { '$item' => 'id' } },
                               'corpo' => { 'content' => 'Ligar' })
      comecar!(planejar!(conta, admin, notas))
    end
    let(:notas_dos_contatos) { Note.where(contact_id: contatos.map(&:id)) }

    # -> o item que estava no meio quando o quarto caiu.
    def cair_no_quarto(onde)
      vez = 0
      allow(Autonomia::Guide::Diario).to receive(onde).and_wrap_original do |original, *argumentos, **opcoes, &bloco|
        vez += 1
        raise Sidekiq::Shutdown if vez == 4

        original.call(*argumentos, **opcoes, &bloco)
      end
      expect { rodar_lote!(das_notas) }.to raise_error(Sidekiq::Shutdown)
      das_notas.itens.find_by(status: 'fazendo')
    end

    it 'gravado: o banco mostra que foi feito, e ninguém precisa conferir', :aggregate_failures do
      interrompido = cair_no_quarto(:persistir)
      rodar_lote!(das_notas)

      expect(notas_dos_contatos.group(:contact_id).count.values).to all(eq(1))
      expect(notas_dos_contatos.count).to eq(29)
      expect(interrompido.reload).to have_attributes(status: 'feito', erro: nil)
      expect(das_notas.reload).to have_attributes(feitos: 29, falhas: 0)
      nota = Note.find_by(contact_id: interrompido.record_id)
      expect(Autonomia::Guide::Mudanca.where(record_type: 'Note', record_id: nota.id, operacao: 'create').count).to eq(1)
    end

    it 'a mensagem que saiu enquanto a tarefa estava caída não a pausa' do
      cair_no_quarto(:persistir)
      travel 4.minutes do
        conversa = create(:conversation, account: conta)
        create(:message, :bot_message, conversation: conversa, account: conta, message_type: :outgoing, created_at: 1.minute.ago)
        rodar_lote!(das_notas)
      end

      expect(das_notas.reload.motivo_pausa).not_to eq('mensagens')
    end

    # #4085: dois lotes depois também não, nem quando ela foi para alguém em quem o lote que caiu mexeu.
    it 'nem o lote seguinte pausa por ela', :aggregate_failures do
      cair_no_quarto(:persistir)
      travel 4.minutes do
        do_lote = Contact.find(das_notas.itens.where(status: 'feito').first.record_id)
        conversa = create(:conversation, account: conta, contact: do_lote)
        create(:message, :bot_message, conversation: conversa, account: conta, message_type: :outgoing, created_at: 1.minute.ago)
        rodar_lote!(das_notas)
        expect(das_notas.reload.status).to eq('aguardando_ok_canario')
        das_notas.mudar!('seguir')
        rodar_lote!(das_notas)
      end

      expect(das_notas.reload.motivo_pausa).not_to eq('mensagens')
      expect(das_notas.lotes).to eq(2)
    end

    it 'sem registro no banco: o relatório diz qual conferir', :aggregate_failures do
      interrompido = cair_no_quarto(:gravando)
      rodar_lote!(das_notas)

      expect(notas_dos_contatos.count).to eq(28)
      nome = Contact.find(interrompido.record_id).name
      expect(interrompido.reload).to have_attributes(status: 'conferir', erro: nome)
      linha = das_notas.reload.para_tela['nao_feitos'].sole
      expect(linha).to include('status' => 'conferir', 'motivo' => include(nome), 'total' => 1)
      expect(linha['telas'].sole).to include('route_name' => 'contacts_edit', 'params' => { 'contactId' => interrompido.record_id.to_s })
      expect(das_notas).to have_attributes(feitos: 28, falhas: 1)
    end
  end

  it 'a plataforma que falha no meio de criar deixa o item para conferir, e não como falha comum', :aggregate_failures do
    allow_any_instance_of(Autonomia::Guide::Acoes).to receive(:executar) # rubocop:disable RSpec/AnyInstance
      .and_return(Autonomia::Guide::Acoes::Resultado.new(ok: false, incerto: true, mensagem: 'Não consegui.'))
    notas = receita_de_nomes('acao' => 'POST contacts/:contact_id/notes', 'caminho' => { 'contact_id' => { '$item' => 'id' } },
                             'corpo' => { 'content' => 'Ligar' })
    das_notas = comecar!(planejar!(conta, admin, notas))
    rodar_lote!(das_notas)

    item = das_notas.itens.order(:posicao).first
    expect(item).to have_attributes(status: 'conferir', erro: Contact.find(item.record_id).name)
    linha = das_notas.reload.para_tela['nao_feitos'].sole
    expect(linha['total']).to eq(das_notas.falhas)
    expect(linha['telas'].size).to eq(5)
    expect(das_notas.itens.where(status: 'conferir').pluck(:erro)).to all(satisfy { |nome| linha['motivo'].include?(nome) })
    expect(das_notas.motivo_pausa).to eq('falhas')
  end

  it 'sem nada por fazer, o que ficou na dúvida vai para o relatório final, e não para uma pausa', :aggregate_failures do
    allow_any_instance_of(Autonomia::Guide::Acoes).to receive(:executar) # rubocop:disable RSpec/AnyInstance
      .and_return(Autonomia::Guide::Acoes::Resultado.new(ok: false, incerto: true, mensagem: 'Não consegui.'))
    notas = receita_de_nomes('acao' => 'POST contacts/:contact_id/notes', 'caminho' => { 'contact_id' => { '$item' => 'id' } },
                             'corpo' => { 'content' => 'Ligar' })
    das_notas = comecar!(planejar!(conta, admin, notas))
    das_notas.itens.where(posicao: 3..).delete_all
    rodar_lote!(das_notas)

    expect(das_notas.reload).to have_attributes(status: 'concluida', motivo_pausa: nil, falhas: 3)
  end

  it 'o item que outro lote já pegou não é feito outra vez', :aggregate_failures do
    item = tarefa.itens.pendentes.first
    parado = Autonomia::Guide::TarefaItem.find(item.id)

    expect(item.comecar!('Rita')).to be(true)
    item.concluir!('feito')

    expect(parado.comecar!('Rita')).to be(false)
    expect(parado.status).to eq('feito')
  end

  # AC-TL7 — cada gatilho de pausa leva a `pausada` com o motivo legível.
  describe 'as pausas automáticas' do
    def expect_pausou_por(motivo)
      tarefa.reload
      expect(tarefa.status).to eq('pausada')
      expect(tarefa.motivo_pausa).to eq(motivo)
      expect(tarefa.para_tela['motivo']).to eq(I18n.t("autonomia.guide.tarefa.motivo.#{motivo}"))
    end

    it 'pausa quando mais de 20% do lote falha' do
      contatos.first(6).each { |contato| contato.update_columns(name: '') } # rubocop:disable Rails/SkipsModelValidations
      allow_any_instance_of(Autonomia::Guide::Acoes).to receive(:executar).and_wrap_original do |original, acao, dados| # rubocop:disable RSpec/AnyInstance
        next Autonomia::Guide::Acoes::Resultado.new(ok: false, mensagem: 'recusado') if dados[:corpo][:name].blank?

        original.call(acao, dados)
      end

      rodar_lote!(tarefa)
      expect_pausou_por('falhas')
    end

    it 'pausa quando sai mensagem da conta durante o lote' do
      tarefa
      conversa = create(:conversation, account: conta, contact: contatos.first)
      allow_any_instance_of(Autonomia::Guide::Acoes).to receive(:executar).and_wrap_original do |original, *argumentos| # rubocop:disable RSpec/AnyInstance
        create(:message, :bot_message, conversation: conversa, account: conta) unless Message.outgoing.exists?
        original.call(*argumentos)
      end

      rodar_lote!(tarefa)
      expect_pausou_por('mensagens')
    end

    it 'não pausa por mensagem de atividade nem de pessoa da equipe', :aggregate_failures do
      conversa = create(:conversation, account: conta, contact: contatos.first)
      create(:message, conversation: conversa, account: conta, message_type: :activity, content: 'etiqueta posta')
      create(:message, conversation: conversa, account: conta, message_type: :outgoing, sender: admin)

      rodar_lote!(tarefa)
      expect(tarefa.reload.status).to eq('aguardando_ok_canario')
    end

    # #4085: o novo limite é o que a tela mostrou, e basta aceitar uma vez.
    it 'pede um novo limite uma vez só e vai até o fim', :aggregate_failures do
      tarefa.update!(teto_custo: 0.0000001)
      rodar_lote!(tarefa)
      expect(tarefa.reload).to have_attributes(status: 'pausada', motivo_pausa: 'custo')
      limite = tarefa.novo_limite
      expect(tarefa.para_tela['motivo']).to include(format('%.2f', limite))

      expect(tarefa.mudar!('retomar', **tarefa.ao_retomar)).to be(true)
      rodar_sem_parar!

      expect(tarefa.reload.status).to eq('concluida')
      expect(tarefa.teto_custo).to eq(limite)
      expect(tarefa.custo).to be <= limite
    end

    it 'pausa quando a cota do Jev acaba' do
      tarefa.update!(receita: tarefa.receita.merge('classificar' => classificar))
      comecar!(tarefa.reload.tap { |t| t.update_columns(status: 'amostra_pronta') }) # rubocop:disable Rails/SkipsModelValidations
      allow(Autonomia::Guide::Tarefas::Jev).to receive(:restante).and_return(0)

      rodar_lote!(tarefa)
      expect_pausou_por('cota_jev')
    end

    # #3117: deixar de administrar não para a tarefa (cada item sai com a permissão de quem pediu); sair da conta, sim.
    it 'pausa quando o dono sai da conta' do
      tarefa
      conta.account_users.find_by(user: admin).destroy!

      rodar_lote!(tarefa)
      expect_pausou_por('fora_da_conta')
    end

    it 'pausa quando fica parte sem desfazer' do
      allow_any_instance_of(Autonomia::Guide::Diario::Sessao).to receive(:pendencias).and_return(['labels']) # rubocop:disable RSpec/AnyInstance

      rodar_lote!(tarefa)
      expect_pausou_por('pendencia')
    end
  end

  # #4085: numa conta com robô atendendo, o lote grande anda até o fim.
  describe 'as mensagens da conta durante o lote' do
    let(:conversa) { create(:conversation, account: conta, contact: contatos.first) }

    def expect_ir_ate_o_fim
      rodar_lote!(tarefa)
      expect(tarefa.reload.status).to eq('aguardando_ok_canario')
      tarefa.mudar!('seguir')
      rodar_sem_parar!
      expect(tarefa.reload.status).to eq('concluida')
    end

    # O que chega à conta com o lote andando. Fora do diário dele: a mensagem é de outro processo, não uma mudança do lote.
    def durante_o_lote(&)
      allow(Autonomia::Guide::Execucao).to receive(:create!).and_wrap_original do |original, **dados|
        original.call(**dados).tap(&)
      end
    end

    def durante_o_preparo
      allow_any_instance_of(Autonomia::Guide::Tarefas::Preparo).to receive(:preparar).and_wrap_original do |original, *ids, **opcoes| # rubocop:disable RSpec/AnyInstance
        yield
        original.call(*ids, **opcoes)
      end
    end

    it 'não para pela resposta do robô a quem acabou de escrever', :aggregate_failures do
      durante_o_lote do
        create(:message, conversation: conversa, account: conta, message_type: :incoming)
        create(:message, :bot_message, conversation: conversa, account: conta)
      end

      expect_ir_ate_o_fim
    end

    it 'não para por mensagem a quem o lote não mexeu nem por nota interna', :aggregate_failures do
      de_fora = create(:conversation, account: conta)
      durante_o_lote do
        create(:message, :bot_message, conversation: de_fora, account: conta)
        create(:message, :bot_message, conversation: conversa, account: conta, private: true)
      end

      expect_ir_ate_o_fim
    end

    it 'para pela automação mesmo quando o cliente acabou de escrever', :aggregate_failures do
      durante_o_lote do
        create(:message, conversation: conversa, account: conta, message_type: :incoming)
        create(:message, :bot_message, conversation: conversa, account: conta, content_attributes: { automation_rule_id: 1 })
      end

      rodar_lote!(tarefa)
      expect(tarefa.reload.motivo_pausa).to eq('mensagens')
    end

    it 'não para pela regra que respondeu ao cliente antes de o lote mudar alguma coisa' do
      tarefa
      durante_o_preparo do
        create(:message, conversation: conversa, account: conta, message_type: :incoming)
        create(:message, :bot_message, conversation: conversa, account: conta, content_attributes: { automation_rule_id: 1 })
      end

      rodar_lote!(tarefa)
      expect(tarefa.reload.status).to eq('aguardando_ok_canario')
    end

    it 'conta a mensagem que saiu durante a pausa por outro motivo', :aggregate_failures do
      tarefa.update!(teto_custo: 0.0000001)
      rodar_lote!(tarefa)
      expect(tarefa.reload.motivo_pausa).to eq('custo')
      create(:message, :bot_message, conversation: conversa, account: conta)

      tarefa.mudar!('retomar', **tarefa.ao_retomar)
      rodar_lote!(tarefa)
      expect(tarefa.reload).to have_attributes(status: 'pausada', motivo_pausa: 'mensagens', feitos: 25)
    end

    it 'vê no lote seguinte a mensagem que o anterior acordou tarde', :aggregate_failures do
      rodar_lote!(tarefa)
      tarefa.reload.mudar!('seguir')
      vez = 0
      durante_o_lote do
        vez += 1
        create(:message, :bot_message, conversation: conversa, account: conta) if vez == 1
      end

      rodar_lote!(tarefa)
      expect(tarefa.reload.status).to eq('rodando')
      rodar_lote!(tarefa)
      expect(tarefa.reload).to have_attributes(status: 'pausada', motivo_pausa: 'mensagens', feitos: 50)
    end

    it 'vê a mensagem que o lote anterior acordou enquanto o seguinte se preparava', :aggregate_failures do
      inicio = Time.current.change(usec: 0)
      tarefa
      travel_to(inicio)
      rodar_lote!(tarefa)
      tarefa.reload.mudar!('seguir')
      vez = 0
      durante_o_preparo do
        vez += 1
        next unless vez == 1

        travel_to(inicio + 58.seconds)
        create(:message, :bot_message, conversation: conversa, account: conta)
        travel_to(inicio + 65.seconds)
      end

      travel_to(inicio + 55.seconds)
      rodar_lote!(tarefa)
      expect(tarefa.reload.status).to eq('rodando')
      rodar_lote!(tarefa)
      expect(tarefa.reload).to have_attributes(status: 'pausada', motivo_pausa: 'mensagens', feitos: 50)
    ensure
      travel_back
    end

    it 'o lote em que tudo foi pulado não olha as mensagens da conta' do
      create(:message, :bot_message, conversation: conversa, account: conta)
      vazia = Autonomia::Guide::Execucao.abrir(account: conta, user: admin)

      expect(Autonomia::Guide::Tarefas::MensagensDoLote.new(vazia)).not_to be_saiu(1.minute.ago, 1.minute.from_now)
    end

    it 'o lote que caiu no primeiro item também não' do
      create(:message, :bot_message, conversation: conversa, account: conta)
      caiu = Autonomia::Guide::Execucao.abrir(account: conta, user: admin)
      caiu.comecar_passo(acao: 'PATCH contacts/:id', frase: 'Acertar o nome')

      expect(Autonomia::Guide::Tarefas::MensagensDoLote.new(caiu)).not_to be_saiu(1.minute.ago, 1.minute.from_now)
    end

    it 'vê a mensagem a quem era dono do registro que o lote apagou' do
      nota = create(:note, account: conta, contact: contatos.last, user: admin)
      do_contato = create(:conversation, account: conta, contact: contatos.last)
      execucao = Autonomia::Guide::Execucao.abrir(account: conta, user: admin)
      Autonomia::Guide::Diario.gravando(execucao, 0) { nota.destroy! }
      create(:message, :bot_message, conversation: do_contato, account: conta)

      expect(Autonomia::Guide::Tarefas::MensagensDoLote.new(execucao)).to be_saiu(1.minute.ago, 1.minute.from_now)
    end

    it 'para uma vez pela automação que o lote acordou, e não de novo depois do sim', :aggregate_failures do
      # Um cliente de cada lote: a automação fala com alguém em todos eles.
      conversas = [0, 25, 50].map { |indice| create(:conversation, account: conta, contact: contatos[indice]) }
      durante_o_lote { conversas.each { |cada| create(:message, :bot_message, conversation: cada, account: conta) } }

      rodar_lote!(tarefa)
      expect(tarefa.reload.motivo_pausa).to eq('mensagens')
      tarefa.mudar!('retomar', **tarefa.ao_retomar)
      rodar_sem_parar!

      expect(tarefa.reload.status).to eq('concluida')
    end
  end

  # AC-TL10 — desfazer tudo: do último lote ao primeiro, e a edição de uma pessoa fica.
  describe 'desfazer tudo' do
    it 'volta 59 ao original e preserva o que a pessoa editou, como conflito', :aggregate_failures do
      rodar_lote!(tarefa)
      tarefa.reload.mudar!('seguir')
      3.times { rodar_lote!(tarefa) }
      editado = contatos[30]
      editado.reload.update!(name: 'Nome Que A Pessoa Escolheu')

      tarefa.reload.mudar!('desfazer')
      Autonomia::Guide::DesfazerTarefaJob.perform_now(tarefa.id)

      tarefa.reload
      expect(tarefa.status).to eq('desfeita')
      expect(editado.reload.name).to eq('Nome Que A Pessoa Escolheu')
      expect(nomes.count { |nome| nome.start_with?('CLIENTE NUMERO') }).to eq(59)
      expect(tarefa.relatorio['desfazer']).to include('lotes' => 3, 'lotes_desfeitos' => 3, 'desfeitas' => 59, 'conflitos_total' => 1)
      expect(tarefa.relatorio['desfazer']['conflitos'].first).to include('id' => editado.id, 'motivo' => 'changed_after')
    end

    # O job de desfazer morreu no meio: a vigia retoma, senão a tarefa ficaria "desfazendo" para sempre.
    it 'a vigia retoma o desfazer parado e ele termina só com os lotes que faltavam', :aggregate_failures do
      rodar_lote!(tarefa)
      tarefa.reload.mudar!('desfazer')
      tarefa.update_columns(updated_at: 10.minutes.ago) # rubocop:disable Rails/SkipsModelValidations

      expect { Autonomia::Guide::TarefasVigiaJob.perform_now }
        .to have_enqueued_job(Autonomia::Guide::DesfazerTarefaJob).with(tarefa.id)
      Autonomia::Guide::DesfazerTarefaJob.perform_now(tarefa.id)
      expect(tarefa.reload.status).to eq('desfeita')
    end
  end

  # AC-TL12 — o Jev recebe o registro sem e-mail nem telefone.
  it 'manda ao Jev o registro sem e-mail e sem telefone', :aggregate_failures do
    contatos.first.update!(phone_number: '+5511999990000')
    estados = []
    allow_any_instance_of(TypesafeAi::Decisor).to receive(:decidir) do |_jev, decisor:, estado:| # rubocop:disable RSpec/AnyInstance
      estados << estado.para_o_jev(decisor).to_json
      TypesafeAi::Decisor::Resultado.new(resposta: 'sim', certeza: 0.9, modelo: 'jev')
    end
    planejar!(conta, admin, receita_de_nomes('classificar' => classificar))

    expect(estados.join).to include('CLIENTE NUMERO 1')
    expect(estados.join).not_to include('cliente1@exemplo.com', '99999', 'exemplo.com')
  end
end

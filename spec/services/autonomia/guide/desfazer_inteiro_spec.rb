require 'rails_helper'

# #4085: o desfazer do Guia devolve também o que a plataforma grava por fora do model — etiqueta, foto, ritmo de envio,
# vínculo solto por SQL — e o que ela copia para outros registros. E o que não dá para devolver vira conflito, sem erro.
# rubocop:disable RSpec/DescribeClass
RSpec.describe 'Desfazer inteiro do Guia' do
  include ActiveJob::TestHelper

  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:execucao) { Autonomia::Guide::Execucao.abrir(account: conta, user: admin) }
  let(:conversa) { create(:conversation, account: conta) }
  let(:contato) { create(:contact, account: conta) }

  def gravando(passo = 0, &)
    Autonomia::Guide::Diario.gravando(execucao, passo, &)
  end

  def desfazer(qual = execucao)
    Autonomia::Guide::Desfazer.new(execucao: qual.reload, user: admin).perform
  end

  describe 'etiqueta' do
    let!(:etiqueta) { conta.labels.create!(title: 'antiga') }

    before do
      conversa.update_labels(['antiga'])
      contato.update_labels(['antiga'])
    end

    def renomear
      gravando { etiqueta.update!(title: 'nova') }
      Labels::UpdateJob.perform_now('nova', 'antiga', conta.id)
    end

    describe 'apagada' do
      let(:apagada_em) { Time.current }

      def apagar
        gravando { etiqueta.destroy! }
        apagada_em
      end

      def plataforma_tira
        Labels::RemoveAssociationsJob.perform_now(label_title: 'antiga', account_id: conta.id, label_deleted_at: apagada_em, label_id: etiqueta.id)
      end

      def etiquetas = [Conversation.find(conversa.id).label_list, Contact.find(contato.id).label_list]

      it 'volta com as conversas e os contatos que a usavam, sem avisar ninguém', :aggregate_failures do
        apagar
        plataforma_tira
        expect(etiquetas).to eq([[], []])

        expect { perform_enqueued_jobs(only: Autonomia::Guide::DevolverEtiquetaJob) { desfazer } }.not_to(change(Message, :count))

        expect(conta.labels.find(etiqueta.id).title).to eq('antiga')
        expect(etiquetas).to eq([['antiga'], ['antiga']])
        expect(Conversation.find(conversa.id).cached_label_list_array).to eq(['antiga'])
      end

      it 'volta de um jeito que o pedido que a pôs também pode ser desfeito', :aggregate_failures do
        outro = create(:contact, account: conta)
        pedido_de_antes = Autonomia::Guide::Execucao.abrir(account: conta, user: admin)
        Autonomia::Guide::Diario.gravando(pedido_de_antes, 0) { outro.update_labels(['antiga']) }
        apagar
        plataforma_tira
        perform_enqueued_jobs(only: Autonomia::Guide::DevolverEtiquetaJob) { desfazer }
        expect(Contact.find(outro.id).label_list).to eq(['antiga'])

        desfazer(pedido_de_antes)

        expect(Contact.find(outro.id).label_list).to eq([])
        expect(etiquetas).to eq([['antiga'], ['antiga']])
      end

      it 'não volta a quem a pessoa já tirou desfazendo o outro pedido antes de o job rodar' do
        outro = create(:contact, account: conta)
        pedido_de_antes = Autonomia::Guide::Execucao.abrir(account: conta, user: admin)
        Autonomia::Guide::Diario.gravando(pedido_de_antes, 0) { outro.update_labels(['antiga']) }
        apagar
        plataforma_tira

        desfazer
        desfazer(pedido_de_antes)
        perform_enqueued_jobs(only: Autonomia::Guide::DevolverEtiquetaJob)

        expect([Contact.find(outro.id).label_list, *etiquetas]).to eq([[], ['antiga'], ['antiga']])
      end

      it 'desfeita antes de a plataforma tirar, ninguém a perde nem a ganha duas vezes', :aggregate_failures do
        apagar
        perform_enqueued_jobs(only: Autonomia::Guide::DevolverEtiquetaJob) { desfazer }
        plataforma_tira

        expect(etiquetas).to eq([['antiga'], ['antiga']])
        expect(ActsAsTaggableOn::Tagging.where(taggable: conversa, context: 'labels').count).to eq(1)
      end
    end

    it 'renomeada volta também nas conversas e nos contatos', :aggregate_failures do
      renomear
      expect(Conversation.find(conversa.id).label_list).to eq(['nova'])

      perform_enqueued_jobs(only: Autonomia::Guide::DevolverNomeDaEtiquetaJob) { desfazer }

      expect(etiqueta.reload.title).to eq('antiga')
      expect(Conversation.find(conversa.id).label_list).to eq(['antiga'])
      expect(Conversation.find(conversa.id).cached_label_list_array).to eq(['antiga'])
      expect(Contact.find(contato.id).label_list).to eq(['antiga'])
    end

    it 'renomeada não mexe nas conversas quando outra etiqueta já usa o nome que o Guia tinha posto' do
      renomear
      desfazer
      conta.labels.create!(title: 'nova')

      Autonomia::Guide::DevolverNomeDaEtiquetaJob.perform_now(conta.id, [[etiqueta.id, 'nova', 'antiga']])

      expect(Conversation.find(conversa.id).label_list).to eq(['nova'])
    end

    it 'renomeada de novo por outra pessoa antes do job, leva as conversas para o nome de agora', :aggregate_failures do
      renomear
      desfazer
      etiqueta.reload.update!(title: 'clientes')
      Labels::UpdateJob.perform_now('clientes', 'antiga', conta.id)
      conta.labels.create!(title: 'antiga')

      Autonomia::Guide::DevolverNomeDaEtiquetaJob.perform_now(conta.id, [[etiqueta.id, 'nova', 'antiga']])

      expect(Conversation.find(conversa.id).label_list).to eq(['clientes'])
      expect(Contact.find(contato.id).label_list).to eq(['clientes'])
    end

    # A 'nova' largou o nome 'azul' e alguém o deu à outra: sem esperar a vez, as conversas das duas virariam uma lista só.
    it 'não mistura as conversas quando outra do mesmo pedido já tem o nome que ela ainda vai largar', :aggregate_failures do
      verde = conta.labels.create!(title: 'verde')
      outra = create(:conversation, account: conta)
      conversa.update_labels(['azul'])
      outra.update_labels(['roxo'])
      verde.update!(title: 'azul')

      Autonomia::Guide::DevolverNomeDaEtiquetaJob.perform_now(conta.id, [[verde.id, 'roxo', 'verde'], [etiqueta.id, 'azul', 'antiga']])

      expect(Conversation.find(conversa.id).label_list).to eq(['antiga'])
      expect(Conversation.find(outra.id).label_list).to eq(['azul'])
    end

    # O caminho inteiro: o Guia renomeia as duas, a pessoa desfaz, e a outra ganha, antes do job, o nome que a primeira tinha.
    [true, false].each do |antiga_primeiro|
      it "cada conversa e cada contato fica só com a sua, no nome de agora (antiga #{antiga_primeiro ? 'antes' : 'depois'})", :aggregate_failures do
        verde = conta.labels.create!(title: 'verde')
        da_verde = [create(:conversation, account: conta), create(:contact, account: conta)]
        da_verde.each { |registro| registro.update_labels(['verde']) }
        trocas = [[etiqueta, 'antiga', 'azul'], [verde, 'verde', 'roxo']]
        trocas.reverse! unless antiga_primeiro
        gravando { trocas.each { |qual, _antes, depois| qual.update!(title: depois) } }
        trocas.each { |_qual, antes, depois| Labels::UpdateJob.perform_now(depois, antes, conta.id) }

        desfazer
        verde.reload.update!(title: 'azul')
        Labels::UpdateJob.perform_now('azul', 'verde', conta.id)
        perform_enqueued_jobs(only: Autonomia::Guide::DevolverNomeDaEtiquetaJob)

        etiquetas = ->(registro) { registro.class.find(registro.id).label_list }
        expect([conversa, contato].map(&etiquetas)).to all(eq(['antiga']))
        expect(da_verde.map(&etiquetas)).to all(eq(['azul']))
      end
    end

    it 'com o nome antigo já reutilizado, conta o conflito, não dá erro e devolve o resto', :aggregate_failures do
      outra = conta.labels.create!(title: 'outra', color: '#111111')
      gravando do
        outra.update!(color: '#222222')
        etiqueta.update!(title: 'nova')
      end
      conta.labels.create!(title: 'antiga')

      relatorio = nil
      expect { relatorio = desfazer }.not_to have_enqueued_job(Autonomia::Guide::DevolverNomeDaEtiquetaJob)

      expect(etiqueta.reload.title).to eq('nova')
      expect(outra.reload.color).to eq('#111111')
      expect(relatorio['conflitos'].sole).to include('motivo' => 'already_taken', 'texto' => be_present)
    end

    it 'apagada com o nome já reutilizado também é conflito, não erro' do
      solta = conta.labels.create!(title: 'solta')
      gravando { solta.destroy! }
      conta.labels.create!(title: 'solta')

      expect(desfazer['conflitos'].sole).to include('motivo' => 'already_taken')
    end

    it 'posta na conversa sai, e a que outra pessoa pôs depois fica', :aggregate_failures do
      gravando { Conversation.find(conversa.id).update_labels(%w[antiga vip]) }
      Conversation.find(conversa.id).update_labels(%w[antiga vip da-pessoa])

      relatorio = desfazer
      depois = Conversation.find(conversa.id)

      expect(depois.label_list).to contain_exactly('antiga', 'da-pessoa')
      expect(depois.cached_label_list_array).to contain_exactly('antiga', 'da-pessoa')
      expect(relatorio['conflitos']).to be_empty
    end

    it 'tirada do contato volta, sem virar parte que não volta', :aggregate_failures do
      gravando { Contact.find(contato.id).update_labels([]) }

      expect(execucao.reload.pendencias).to be_empty
      desfazer
      expect(Contact.find(contato.id).label_list).to eq(['antiga'])
    end

    it 'tirada e já posta de novo por outra pessoa não aparece repetida' do
      gravando { Contact.find(contato.id).update_labels([]) }
      Contact.find(contato.id).update_labels(['antiga'])

      desfazer

      expect(Contact.find(contato.id).labels.pluck(:name)).to eq(['antiga'])
    end
  end

  describe 'a lista que o painel de cada pessoa guarda' do
    let(:caixa) { create(:inbox, account: conta) }
    # Já existia antes do Guia: senão o desfazer apagaria o próprio time.
    let!(:time) { create(:team, account: conta) }

    # O relógio anda: a chave é o segundo em que a lista mudou.
    def chaves_depois_de_desfazer
      antes = conta.cache_keys
      travel(1.minute) { desfazer }
      conta.cache_keys.reject { |lista, chave| antes[lista] == chave }.keys
    end

    it 'é relida quando a etiqueta alterada volta e a resposta pronta apagada reaparece' do
      etiqueta = conta.labels.create!(title: 'vip', color: '#111111')
      pronta = conta.canned_responses.create!(short_code: 'oi', content: 'Olá!')
      gravando do
        etiqueta.update!(color: '#222222')
        pronta.destroy!
      end

      expect(chaves_depois_de_desfazer).to contain_exactly(:label, :canned_response)
    end

    it 'é relida quando volta quem o Guia tirou da caixa e sai quem ele pôs no time', :aggregate_failures do
      caixa.add_members([admin.id])
      gravando do
        caixa.remove_members([admin.id])
        time.add_members([admin.id])
      end

      expect(chaves_depois_de_desfazer).to contain_exactly(:inbox, :team)
      expect(caixa.reload.members).to include(admin)
      expect(time.reload.members).to be_empty
    end
  end

  describe 'a conversa que o agente de IA pegou antes de a pessoa desfazer' do
    let(:caixa) { create(:inbox, account: conta) }
    let(:agente) { criar_agente_ia(conta, 'Bia').tap { |bia| bia.update!(enabled: false) } }

    def conectar! = Autonomia::Agents::Operate::InboxConnector.new(agent: agente, inbox: caixa, ativar: true).perform(connect: true)

    it 'vai para a equipe quando ele sai da caixa', :aggregate_failures do
      gravando { conectar! }
      pega = create(:conversation, account: conta, inbox: caixa.reload)
      expect(pega.ai_assignee).to be_present

      desfazer

      expect(pega.reload).to have_attributes(ai_assignee: nil, status: 'open')
      expect(Autonomia::Agents::AgentInbox.exists?(inbox_id: caixa.id)).to be(false)
    end

    it 'vai para a equipe quando ele volta a ficar parado', :aggregate_failures do
      conectar!
      agente.update!(enabled: false)
      gravando { agente.update!(enabled: true) }
      pega = create(:conversation, account: conta, inbox: caixa.reload)
      expect(pega.ai_assignee).to be_present

      desfazer

      expect(pega.reload).to have_attributes(ai_assignee: nil, status: 'open')
      expect(agente.reload.enabled).to be(false)
    end
  end

  it 'devolve o ritmo de envio de antes', :aggregate_failures do
    ritmo = { 'intervalo' => { 'horas' => 4 } }
    conta.update_columns(settings: conta.settings.to_h.merge('ritmo_de_envio' => ritmo)) # rubocop:disable Rails/SkipsModelValidations
    guia = Autonomia::Guide::Contexto.new(account: conta, user: admin)
    outra_escolha = { 'escolha_da_pessoa' => true }

    resultado = guia.executar('PATCH ritmo_de_envio', { caminho: {}, corpo: { limite: { mensagens: 3, dias: 7 } }, descricao: 'Limite.' })
    expect(resultado.ok).to be(true)
    expect(Autonomia::RitmoDeEnvio::Config.da(Account.find(conta.id)).limite).to eq('mensagens' => 3, 'dias' => 7)

    # Outra pessoa muda outra configuração no meio: a dela fica, e a do Guia volta.
    agora = Account.find(conta.id)
    agora.update_columns(settings: agora.settings.to_h.merge(outra_escolha)) # rubocop:disable Rails/SkipsModelValidations
    desfazer(Autonomia::Guide::Execucao.where(account: conta).last)

    expect(Account.find(conta.id).settings).to include({ 'ritmo_de_envio' => ritmo }.merge(outra_escolha))
  end

  describe 'arquivo' do
    before { contato.avatar.attach(io: StringIO.new('img'), filename: 'avatar.png', content_type: 'image/png') }

    it 'a foto tirada volta, e a limpeza marcada não a apaga depois', :aggregate_failures do
      foto = contato.avatar.blob
      gravando { contato.avatar.purge }
      expect(Contact.find(contato.id).avatar).not_to be_attached

      desfazer
      ActiveStorage::PurgeJob.perform_now(ActiveStorage::Blob.find(foto.id))

      expect(Contact.find(contato.id).avatar.download).to eq('img')
    end

    it 'sem desfazer, o arquivo só some depois do prazo', :aggregate_failures do
      foto = contato.avatar.blob
      prazo = Autonomia::Guide::Execucao::PRAZO.from_now
      gravando { contato.avatar.purge }

      expect(ActiveStorage::Blob.exists?(foto.id)).to be(true)
      limpeza = enqueued_jobs.select { |job| job['job_class'] == 'ActiveStorage::PurgeJob' }.sole
      expect(limpeza[:at]).to be > prazo.to_f

      ActiveStorage::PurgeJob.perform_now(ActiveStorage::Blob.find(foto.id))
      expect(ActiveStorage::Blob.exists?(foto.id)).to be(false)
    end

    it 'a foto trocada volta à anterior' do
      gravando { contato.update!(avatar: { io: StringIO.new('outra'), filename: 'outra.png', content_type: 'image/png' }) }

      desfazer

      expect(Contact.find(contato.id).avatar.download).to eq('img')
    end
  end

  it 'a foto que outra pessoa pôs depois fica', :aggregate_failures do
    contato.avatar.attach(io: StringIO.new('img'), filename: 'avatar.png', content_type: 'image/png')
    gravando { contato.avatar.purge }
    Contact.find(contato.id).avatar.attach(io: StringIO.new('da pessoa'), filename: 'b.png', content_type: 'image/png')

    relatorio = desfazer

    expect(Contact.find(contato.id).avatar.download).to eq('da pessoa')
    expect(ActiveStorage::Attachment.where(record: contato, name: 'avatar').count).to eq(1)
    expect(relatorio['conflitos'].sole).to include('motivo' => 'changed_after')
  end

  # `dependent: :nullify` solta os contatos por SQL: o caderno não via, e a empresa voltava vazia.
  it 'a empresa apagada volta com os contatos dela' do
    empresa = create(:company, account: conta)
    contato.update!(company: empresa)
    gravando { Company.find(empresa.id).destroy! }

    desfazer

    expect(contato.reload.company_id).to eq(empresa.id)
  end

  it 'quando a empresa não volta, os contatos não ficam presos a ela', :aggregate_failures do
    empresa = create(:company, account: conta, domain: 'exemplo.com')
    contato.update!(company: empresa)
    gravando { Company.find(empresa.id).destroy! }
    create(:company, account: conta, domain: 'exemplo.com')

    relatorio = desfazer

    expect(relatorio['conflitos'].pluck('motivo')).to contain_exactly('already_taken', 'missing_parent')
    expect(contato.reload.company_id).to be_nil
  end

  # A plataforma que ajusta a linha por fora do model logo depois fazia a anotação inteira ser descartada.
  it 'volta mesmo quando a linha é ajustada por SQL no mesmo passo', :aggregate_failures do
    time = create(:team, account: conta, name: 'vendas')
    gravando do
      time.update!(name: 'comercial')
      time.update_columns(updated_at: 1.minute.from_now) # rubocop:disable Rails/SkipsModelValidations
    end

    expect(desfazer['conflitos']).to be_empty
    expect(time.reload.name).to eq('vendas')
  end

  # Com índice único, a troca só volta na ordem inversa de cada gravação.
  it 'devolve duas etiquetas que trocaram de nome entre si, com as conversas de cada uma', :aggregate_failures do
    um = conta.labels.create!(title: 'um')
    dois = conta.labels.create!(title: 'dois')
    outra = create(:conversation, account: conta)
    conversa.update_labels(['um'])
    outra.update_labels(['dois'])
    gravando do
      um.update!(title: 'passagem')
      dois.update!(title: 'um')
      Label.find(um.id).update!(title: 'dois')
    end

    [%w[passagem um], %w[um dois], %w[dois passagem]].each { |novo, velho| Labels::UpdateJob.perform_now(novo, velho, conta.id) }
    expect(Conversation.find(conversa.id).label_list).to eq(['dois'])

    relatorio = nil
    perform_enqueued_jobs(only: Autonomia::Guide::DevolverNomeDaEtiquetaJob) { relatorio = desfazer }

    expect(relatorio['conflitos']).to be_empty
    expect([um.reload.title, dois.reload.title]).to eq(%w[um dois])
    expect([conversa, outra].map { |cada| Conversation.find(cada.id).label_list }).to eq([['um'], ['dois']])
  end

  describe 'dois desfazer ao mesmo tempo' do
    let!(:time) { create(:team, account: conta, name: 'vendas') }

    def travar(vezes)
      falhas = 0
      allow(Autonomia::Guide::PausadasPeloBloco).to receive(:new).and_wrap_original do |original, *args|
        original.call(*args).tap do |pausadas|
          allow(pausadas).to receive(:resolver).and_raise(ActiveRecord::Deadlocked) if (falhas += 1) <= vezes
        end
      end
    end

    before { gravando { time.update!(name: 'comercial') } }

    it 'o que o banco derruba recomeça sozinho, sem contar duas vezes', :aggregate_failures do
      travar(1)

      expect(desfazer).to include('desfeitas' => 1, 'conflitos' => [])
      expect(time.reload.name).to eq('vendas')
      expect(execucao.reload).to be_desfeita
    end

    it 'não insiste para sempre, e nada muda', :aggregate_failures do
      travar(Autonomia::Guide::Desfazer::TENTATIVAS)

      expect { desfazer }.to raise_error(ActiveRecord::Deadlocked)
      expect(time.reload.name).to eq('comercial')
      expect(execucao.reload).not_to be_desfeita
    end
  end

  it 'o link rastreado apagado volta com os cliques e a ligação deles com as conversas', :aggregate_failures do
    link = create(:ctwa_tracked_link, account: conta, clicks_count: 2)
    da_conversa = create(:ctwa_tracked_link_click, account: conta, tracked_link: link, conversation: conversa)
    solto = create(:ctwa_tracked_link_click, account: conta, tracked_link: link)
    antes = [da_conversa, solto].map { |clique| clique.reload.attributes }

    gravando { Ctwa::TrackedLink.find(link.id).destroy! }
    expect(Ctwa::TrackedLinkClick.where(id: [da_conversa.id, solto.id])).to be_empty
    expect(execucao.reload.pendencias).to be_empty

    expect(desfazer['conflitos']).to be_empty
    expect(link.reload).to have_attributes(code: link.code, clicks_count: 2)
    expect([da_conversa, solto].map { |clique| clique.reload.attributes }).to eq(antes)
  end

  describe 'a etapa vazia que era a entrada' do
    let(:funil) { create_crm_pipeline(account: conta, user: admin).first }
    let(:entrada) { funil.stages.first }
    let!(:proposta) { create_crm_stage(account: conta, pipeline: funil, name: 'Proposta') }
    let(:caixa) { create_crm_inbox(account: conta) }
    let!(:no_funil) { conta.crm_pipeline_inboxes.create!(pipeline: funil, inbox: caixa, default_stage: entrada, created_by: admin) }
    let!(:na_caixa) { Crm::InboxSetting.create!(account: conta, inbox: caixa, default_pipeline: funil, default_stage: entrada) }

    before { gravando { Crm::PipelineStages::Destroyer.new(stage: entrada, actor: admin).perform } }

    it 'volta a ser a entrada', :aggregate_failures do
      expect([no_funil, na_caixa].map { |registro| registro.reload.default_stage_id }).to all(eq(proposta.id))

      expect(desfazer['conflitos']).to be_empty

      expect([no_funil, na_caixa].map { |registro| registro.reload.default_stage_id }).to all(eq(entrada.id))
    end

    it 'fica a entrada que outra pessoa escolheu depois', :aggregate_failures do
      fechamento = create_crm_stage(account: conta, pipeline: funil, name: 'Fechamento', position: 2)
      no_funil.reload.update!(default_stage: fechamento)

      expect(desfazer['conflitos'].sole).to include('motivo' => 'changed_after', 'id' => no_funil.id)

      expect(no_funil.reload.default_stage_id).to eq(fechamento.id)
      expect(na_caixa.reload.default_stage_id).to eq(entrada.id)
    end
  end

  it 'mantém o que outra pessoa gravou por cima antes de o passo terminar', :aggregate_failures do
    time = create(:team, account: conta, name: 'vendas')
    gravando do
      time.update!(name: 'comercial')
      Team.where(id: time.id).update_all(name: 'da pessoa') # rubocop:disable Rails/SkipsModelValidations
    end

    expect(desfazer['conflitos'].sole).to include('motivo' => 'changed_after')
    expect(time.reload.name).to eq('da pessoa')
  end

  # Recriada com a hora passada, a espera sairia atrasada para o cliente.
  it 'a automação apagada volta sem as execuções que esperavam a hora', :aggregate_failures do
    regra = create(:automation_rule, account: conta)
    AutomationRulePendingExecution.create!(automation_rule: regra, conversation: conversa, account: conta, episode_key: 'x',
                                           due_at: 1.hour.from_now)
    gravando { AutomationRule.find(regra.id).destroy! }

    expect(execucao.reload.pendencias).to include('automation_rule_pending_executions')
    desfazer
    expect(AutomationRule.exists?(regra.id)).to be(true)
    expect(AutomationRulePendingExecution.where(automation_rule_id: regra.id)).to be_empty
  end

  it 'conta antes de fazer o que o desfazer não devolve' do
    guia = Autonomia::Guide::Contexto.new(account: conta, user: admin)
    acao = 'DELETE portals/:portal_id/categories/:id'

    texto = Autonomia::Agents::Tools::Native::GuiaFormato.new(agent: nil, params: { 'acao' => acao }, operador: guia).call

    expect(texto).to include('não devolve tudo', 'pastas')
  end
end
# rubocop:enable RSpec/DescribeClass

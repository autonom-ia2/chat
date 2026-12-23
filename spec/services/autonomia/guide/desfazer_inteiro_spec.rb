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
    let(:etiqueta) { conta.labels.create!(title: 'antiga') }

    before do
      conversa.update_labels(['antiga'])
      contato.update_labels(['antiga'])
    end

    def renomear
      gravando { etiqueta.update!(title: 'nova') }
      Labels::UpdateJob.perform_now('nova', 'antiga', conta.id)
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

      Autonomia::Guide::DevolverNomeDaEtiquetaJob.perform_now(conta.id, etiqueta.id, 'nova')

      expect(Conversation.find(conversa.id).label_list).to eq(['nova'])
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

  it 'devolve o ritmo de envio de antes', :aggregate_failures do
    ritmo = { 'intervalo' => { 'horas' => 4 } }
    conta.update_columns(settings: conta.settings.to_h.merge('ritmo_de_envio' => ritmo)) # rubocop:disable Rails/SkipsModelValidations
    guia = Autonomia::Guide::Contexto.new(account: conta, user: admin)

    resultado = guia.executar('PATCH ritmo_de_envio', { caminho: {}, corpo: { limite: { mensagens: 3, dias: 7 } }, descricao: 'Limite.' })
    expect(resultado.ok).to be(true)
    expect(Autonomia::RitmoDeEnvio::Config.da(Account.find(conta.id)).limite).to eq('mensagens' => 3, 'dias' => 7)

    desfazer(Autonomia::Guide::Execucao.where(account: conta).last)

    expect(Account.find(conta.id).settings['ritmo_de_envio']).to eq(ritmo)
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

  # `dependent: :nullify` solta os contatos por SQL: o caderno não via, e a empresa voltava vazia.
  it 'a empresa apagada volta com os contatos dela' do
    empresa = create(:company, account: conta)
    contato.update!(company: empresa)
    gravando { Company.find(empresa.id).destroy! }

    desfazer

    expect(contato.reload.company_id).to eq(empresa.id)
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

  it 'junta numa mudança só as alterações da mesma linha no passo', :aggregate_failures do
    time = create(:team, account: conta, name: 'vendas')
    gravando do
      time.update!(name: 'comercial')
      Team.find(time.id).update!(name: 'atacado')
    end

    expect(execucao.mudancas.sole.antes).to include('name' => 'vendas')
    desfazer
    expect(time.reload.name).to eq('vendas')
  end

  it 'conta antes de fazer o que o desfazer não devolve' do
    guia = Autonomia::Guide::Contexto.new(account: conta, user: admin)
    acao = 'DELETE portals/:portal_id/categories/:id'

    texto = Autonomia::Agents::Tools::Native::GuiaFormato.new(agent: nil, params: { 'acao' => acao }, operador: guia).call

    expect(texto).to include('não devolve tudo', 'pastas')
  end
end
# rubocop:enable RSpec/DescribeClass

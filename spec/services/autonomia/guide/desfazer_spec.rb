require 'rails_helper'

# O caderno do Guia e o desfazer (#855), juntos: um só existe para o outro.
#
# O Guia passou a agir sem confirmação. O que protege a conta é voltar atrás,
# e voltar atrás só presta se for exato: mesma linha, mesmo id, mesmos valores
# — e sem apagar o que outra pessoa fez depois.
# rubocop:disable RSpec/DescribeClass
RSpec.describe 'Caderno e desfazer do Guia' do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:execucao) { Autonomia::Guide::Execucao.abrir(account: conta, user: admin) }

  def gravando(passo = 0, &)
    Autonomia::Guide::Diario.gravando(execucao, passo, &)
  end

  def desfazer
    Autonomia::Guide::Desfazer.new(execucao: execucao.reload, user: admin).perform
  end

  describe 'o caderno' do
    it 'anota o que foi criado, alterado e apagado, na ordem', :aggregate_failures do
      etiqueta = conta.labels.create!(title: 'antiga')
      gravando do
        conta.labels.create!(title: 'nova')
        etiqueta.update!(title: 'renomeada')
      end

      expect(execucao.mudancas.map(&:operacao)).to eq(%w[create update])
      expect(execucao.mudancas.last.antes).to include('title' => 'antiga')
      expect(execucao.mudancas.last.depois).to include('title' => 'renomeada')
    end

    # Fora de uma ação do Guia, os callbacks não podem gravar nada: eles rodam
    # em TODA escrita da plataforma.
    it 'não anota nada fora de uma ação do Guia' do
      expect { conta.labels.create!(title: 'solta') }.not_to change(Autonomia::Guide::Mudanca, :count)
    end

    # Transação que voltou atrás dentro do endpoint não aconteceu, e não pode
    # virar mudança a desfazer.
    it 'esquece o que a transação desfez' do
      gravando do
        ActiveRecord::Base.transaction do
          conta.labels.create!(title: 'fantasma')
          raise ActiveRecord::Rollback
        end
      end

      expect(execucao.mudancas).to be_empty
    end

    # Encontrado no teste de produção de 03/10/2026: a linha nasceu e morreu no
    # mesmo passo, o caderno guardou só o "apagou", e o desfazer recriou uma
    # linha que nunca existiu antes do Guia agir.
    it 'não guarda nada da linha que nasceu e morreu no mesmo passo', :aggregate_failures do
      gravando do
        etiqueta = conta.labels.create!(title: 'efemera')
        etiqueta.update!(title: 'efemera-2')
        etiqueta.destroy!
      end

      expect(execucao.mudancas).to be_empty
      desfazer
      expect(conta.labels.where(title: %w[efemera efemera-2])).to be_empty
    end

    # Criada e alterada no mesmo passo: o que existia antes do Guia era nada.
    it 'guarda só a criação da linha que nasceu e mudou no mesmo passo', :aggregate_failures do
      gravando do
        etiqueta = conta.labels.create!(title: 'nova')
        etiqueta.update!(title: 'nova-2')
      end

      expect(execucao.mudancas.map(&:operacao)).to eq(['create'])
      desfazer
      expect(conta.labels.where(title: %w[nova nova-2])).to be_empty
    end

    # Apagar sem callback não deixa "antes" para pôr de volta. A tela tem que
    # avisar, não fingir que tudo volta.
    it 'diz quando algo foi apagado sem passar pelo model' do
      etiqueta = conta.labels.create!(title: 'some')
      gravando { Label.where(id: etiqueta.id).delete_all }

      expect(execucao.reload.pendencias).to eq(['labels'])
    end

    # `dependent: :destroy_async` termina a exclusão num job, depois da
    # requisição e fora do caderno.
    it 'diz quando a exclusão continua em segundo plano' do
      time = conta.teams.create!(name: 'vendas')
      time.team_members.create!(user: admin)
      gravando { time.destroy! }

      expect(execucao.reload.pendencias).to include('ActiveRecord::DestroyAssociationAsyncJob')
    end
  end

  describe 'o desfazer' do
    it 'apaga o que o Guia criou' do
      gravando { conta.labels.create!(title: 'nova') }

      expect { desfazer }.to change(conta.labels, :count).by(-1)
    end

    it 'devolve o valor de antes ao que o Guia alterou' do
      etiqueta = conta.labels.create!(title: 'antiga')
      gravando { etiqueta.update!(title: 'renomeada') }

      desfazer

      expect(etiqueta.reload.title).to eq('antiga')
    end

    # Recriar com outro id quebraria tudo o que apontava para o registro.
    it 'recria o que o Guia apagou, com o mesmo id e os mesmos valores', :aggregate_failures do
      etiqueta = conta.labels.create!(title: 'apagada', description: 'importante', color: '#123456')
      gravando { etiqueta.destroy! }

      desfazer
      volta = Label.find(etiqueta.id)

      expect(volta.title).to eq('apagada')
      expect(volta.description).to eq('importante')
      expect(volta.color).to eq('#123456')
    end

    # O pai apagado leva os filhos (`dependent: :destroy`). Para voltar, o pai
    # precisa existir antes dos filhos — senão a chave estrangeira recusa.
    it 'recria o pai antes dos filhos', :aggregate_failures do
      funil = Crm::Pipeline.create!(account: conta, name: 'Comercial')
      etapa = Crm::PipelineStage.create!(account: conta, pipeline: funil, name: 'Novo')
      gravando { funil.destroy! }

      desfazer

      expect(Crm::Pipeline.exists?(funil.id)).to be(true)
      expect(Crm::PipelineStage.find(etapa.id).pipeline_id).to eq(funil.id)
    end

    # Desfazer não pode apagar trabalho de outra pessoa.
    it 'mantém o que alguém mudou depois e conta no relatório', :aggregate_failures do
      etiqueta = conta.labels.create!(title: 'antiga')
      gravando { etiqueta.update!(title: 'do-guia') }
      etiqueta.update!(title: 'da-pessoa')

      relatorio = desfazer

      expect(etiqueta.reload.title).to eq('da-pessoa')
      expect(relatorio['conflitos'].first).to include('motivo' => 'changed_after', 'campos' => ['title'])
    end

    # Ela pediu ao Guia "desfaz, mas deixa os lembretes" e depois tocou no Desfazer do cartão antigo.
    it 'o que já voltou a ser como era não vira conflito', :aggregate_failures do
      etiqueta = conta.labels.create!(title: 'antiga')
      gravando { etiqueta.update!(title: 'do-guia') }
      etiqueta.update!(title: 'antiga')

      relatorio = desfazer

      expect(etiqueta.reload.title).to eq('antiga')
      expect(relatorio).to include('desfeitas' => 1, 'conflitos' => [])
    end

    # #3122: apagar o contato pelo model levava junto as conversas que o cliente abriu depois.
    it 'não apaga o que o Guia criou quando outra pessoa já pendurou algo nele', :aggregate_failures do
      contato = nil
      gravando { contato = create(:contact, account: conta) }
      conversa = create(:conversation, account: conta, contact: contato)

      relatorio = desfazer

      expect(Contact.exists?(contato.id)).to be(true)
      expect(Conversation.exists?(conversa.id)).to be(true)
      expect(relatorio['conflitos'].first).to include('motivo' => 'has_children', 'texto' => be_present)
    end

    # O card exige etapa do mesmo funil: quem chega primeiro é a etapa de outra pessoa, e o funil fica.
    it 'no funil que ganhou etapa e card depois, conta o conflito em vez de apagar', :aggregate_failures do
      funil = nil
      gravando { funil = Crm::Pipeline.create!(account: conta, name: 'Novo funil') }
      etapa = Crm::PipelineStage.create!(account: conta, pipeline: funil, name: 'Entrada')
      Crm::Card.create!(account: conta, pipeline: funil, stage: etapa, title: 'Cliente', currency: 'BRL')

      relatorio = desfazer

      expect(Crm::Pipeline.exists?(funil.id)).to be(true)
      expect(relatorio['conflitos'].first).to include('motivo' => 'has_children')
      expect(execucao.reload.desfeita_em).to be_present
    end

    # A recusa do próprio model (callback que aborta) estourava no meio do desfazer, sem resposta para a pessoa.
    it 'quando o model recusa sair, conta o conflito e devolve o que o savepoint apagou', :aggregate_failures do
      etiqueta = nil
      gravando { etiqueta = conta.labels.create!(title: 'presa') }
      allow_any_instance_of(Label).to receive(:destroy!).and_raise(ActiveRecord::RecordNotDestroyed) # rubocop:disable RSpec/AnyInstance

      relatorio = desfazer

      expect(Label.exists?(etiqueta.id)).to be(true)
      expect(relatorio['conflitos'].first).to include('motivo' => 'not_destroyed', 'texto' => be_present)
    end

    # O avatar do Gravatar chega depois, por job, fora do caderno: é mídia do contato, não trabalho de outra pessoa.
    it 'não conta o anexo do próprio registro como algo de outra pessoa' do
      contato = nil
      gravando { contato = create(:contact, account: conta) }
      contato.avatar.attach(io: StringIO.new('img'), filename: 'avatar.png', content_type: 'image/png')

      expect { desfazer }.to change(Contact, :count).by(-1)
    end

    it 'desfaz o turno inteiro, de trás para frente', :aggregate_failures do
      funil = nil
      gravando(0) { funil = Crm::Pipeline.create!(account: conta, name: 'Vendas') }
      gravando(1) { Crm::PipelineStage.create!(account: conta, pipeline: funil, name: 'Novo') }

      desfazer

      expect(Crm::Pipeline.exists?(funil.id)).to be(false)
      expect(execucao.reload.desfeita_em).to be_present
    end

    # O cartão diz em cada passo o que ficou: antes, uma conta embaixo da lista não dizia qual.
    it 'cada passo diz se voltou, se ficou ou se voltou só uma parte', :aggregate_failures do
      mexida, inteira, parte, outra = %w[mexida inteira parte outra].map { |titulo| conta.labels.create!(title: titulo) }
      [[mexida], [inteira], [parte, outra]].each do |etiquetas|
        passo = execucao.comecar_passo(acao: 'PATCH labels/:id', frase: 'Mudei.')
        Autonomia::Guide::Diario.gravando(execucao, passo) { etiquetas.each { |etiqueta| etiqueta.update!(description: 'do Guia') } }
        execucao.terminar_passo(passo, feito: true)
      end
      [mexida, parte].each { |etiqueta| Label.find(etiqueta.id).update!(description: 'de outra pessoa') }

      desfazer

      expect(execucao.reload.resumo['passos'].pluck('ficou')).to eq(['tudo', nil, 'parte'])
      expect(outra.reload.description).to be_nil
    end

    it 'não desfaz duas vezes nem depois do prazo', :aggregate_failures do
      gravando { conta.labels.create!(title: 'nova') }
      desfazer

      expect { desfazer }.to raise_error(Autonomia::Guide::Desfazer::Recusado)

      outra = Autonomia::Guide::Execucao.abrir(account: conta, user: admin)
      outra.update!(expira_em: 1.minute.ago)
      expect { Autonomia::Guide::Desfazer.new(execucao: outra, user: admin).perform }
        .to raise_error(Autonomia::Guide::Desfazer::Recusado)
    end
  end

  describe 'a limpeza' do
    it 'apaga o que passou dos 5 dias, com as mudanças junto', :aggregate_failures do
      gravando { conta.labels.create!(title: 'nova') }
      execucao.update!(expira_em: 1.minute.ago)

      Autonomia::Guide::LimparExecucoesJob.perform_now

      expect(Autonomia::Guide::Execucao.exists?(execucao.id)).to be(false)
      expect(Autonomia::Guide::Mudanca.where(execution_id: execucao.id)).to be_empty
    end
  end
end
# rubocop:enable RSpec/DescribeClass

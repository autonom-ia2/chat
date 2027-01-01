require 'rails_helper'

# #2889 parte 2: com a porta da Automação (automacao_porta + automacao_editor), o Guia monta automação no motor novo
# (autonomia/automacoes). Cria e ajusta desligada, com a origem 'guia'; liga só quando a pessoa pede, pelo cartão de
# confirmação e na versão que ela viu; vê o formato da receita; e quem tem a chave de automações faz isso sem ser
# administrador, como em automation_rules.
RSpec.describe Autonomia::Guide::Acoes do
  let(:account_and_admin) { create_account_and_user }
  let(:account) { account_and_admin.first }
  let(:admin) { account_and_admin.last }
  let(:receita) do
    { 'gatilho' => { 'tipo' => 'conversa.resolvida' },
      'passos' => [{ 'id' => 'p1', 'tipo' => 'esperar', 'duracao' => { 'valor' => 1, 'unidade' => 'dias' } }] }
  end
  let(:outra_receita) do
    receita.merge('passos' => [{ 'id' => 'p1', 'tipo' => 'esperar', 'duracao' => { 'valor' => 2, 'unidade' => 'dias' } }])
  end

  before { account.enable_features!('automacao_editor', 'automacao_porta', 'automacao_fundacao') }

  def com_funcao(permissions)
    user, account_user = create_crm_agent(account: account, name: 'Pessoa de Teste')
    account_user.update!(custom_role: CustomRole.create!(account: account, name: "Função #{SecureRandom.hex(4)}",
                                                         permissions: permissions))
    user
  end

  def para(user) = described_class.new(account: account, user: user)

  def criar(user = admin)
    para(user).executar('POST autonomia/automacoes', { corpo: { 'nome' => 'Lembrete', 'receita' => receita } })
  end

  describe 'criar e ajustar' do
    it 'cria desligada, com origem guia, e a criação pela tela continua manual', :aggregate_failures do
      resultado = criar

      expect(resultado.ok).to be(true)
      automacao = Autonomia::Automacao::Definicao.find(resultado.registro)
      expect(automacao.ativa).to be(false)
      expect(automacao.origem).to eq('guia')
      expect(Autonomia::Guide::PeloGuia.agora?).to be(false)
    end

    it 'ajusta com a versão vista e recusa a versão velha', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)
      vista = automacao.versao_ativa_id
      patch = lambda do |base|
        para(admin).executar('PATCH autonomia/automacoes/:id',
                             { caminho: { id: automacao.id }, corpo: { 'receita' => outra_receita, 'base_versao_id' => base } })
      end

      expect(patch.call(vista).ok).to be(true)
      expect(automacao.reload.versao_ativa.receita.dig('passos', 0, 'duracao', 'valor')).to eq(2)
      velha = patch.call(vista)
      expect(velha.ok).to be(false)
      expect(velha.mensagem).to eq(I18n.t('autonomia.automacao.editor.versao_mudou'))
    end

    it 'sem a porta (só com o editor), o Guia não mexe no motor novo' do
      account.disable_features!('automacao_porta')

      expect { criar }.to raise_error(described_class::Recusada, I18n.t('autonomia.guide.automacao_sem_porta'))
    end

    # Ajustar a ligada vale na hora: passa pela confirmação da pessoa, com o aviso. A desligada segue direto.
    it 'ajustar uma automação ligada pede confirmação; a desligada não', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)
      dados = { caminho: { id: automacao.id }, corpo: { 'receita' => outra_receita, 'base_versao_id' => automacao.versao_ativa_id },
                descricao: 'Esperar dois dias' }

      expect(para(admin).desfazivel?('PATCH autonomia/automacoes/:id', dados)).to be(true)

      automacao.assumir_e_religar!(admin, versao_id: automacao.versao_ativa_id)
      expect(para(admin).desfazivel?('PATCH autonomia/automacoes/:id', dados)).to be(false)
      expect { para(admin).conferir!('PATCH autonomia/automacoes/:id', dados) }
        .to raise_error(described_class::Recusada, I18n.t('autonomia.guide.needs_confirmation'))
      expect(para(admin).descrever('PATCH autonomia/automacoes/:id', dados)[:aviso])
        .to eq(I18n.t('autonomia.guide.automacao_ligada_vale_na_hora'))
    end

    # Salvar mantém ligada só se quem salva é quem ligou (Definicao#salvar_versao!); de outra pessoa, ela pausa.
    it 'o aviso do ajuste na ligada depende de quem confirma: quem ligou vale na hora; outra pessoa pausa', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)
      automacao.assumir_e_religar!(admin, versao_id: automacao.versao_ativa_id)
      dados = { caminho: { id: automacao.id }, corpo: { 'receita' => outra_receita, 'base_versao_id' => automacao.versao_ativa_id },
                descricao: 'Esperar dois dias' }
      outra_pessoa = com_funcao(%w[automation_view automation_manage])

      expect(para(admin).descrever('PATCH autonomia/automacoes/:id', dados)[:aviso])
        .to eq(I18n.t('autonomia.guide.automacao_ligada_vale_na_hora'))
      expect(para(outra_pessoa).descrever('PATCH autonomia/automacoes/:id', dados)[:aviso])
        .to eq(I18n.t('autonomia.guide.automacao_ligada_ajuste_pausa'))

      automacao.salvar_versao!(receita: outra_receita, autor: outra_pessoa, base: automacao.versao_ativa_id)
      expect(automacao.reload.ativa).to be(false)
    end

    it 'o sinal do Guia volta a desligado mesmo quando o pedido levanta', :aggregate_failures do
      expect { Autonomia::Guide::PeloGuia.durante { raise ArgumentError, 'falhou' } }.to raise_error(ArgumentError)
      expect(Autonomia::Guide::PeloGuia.agora?).to be(false)
    end

    it 'com automation_manage, cria sem ser administrador' do
      expect(criar(com_funcao(%w[automation_view automation_manage])).ok).to be(true)
    end

    it 'sem automation_manage, ouve que não tem acesso' do
      expect { criar(com_funcao(%w[automation_view])) }
        .to raise_error(described_class::Recusada, I18n.t('autonomia.guide.automation_manage_only'))
    end

    it 'o ensaio passa só com automation_view' do
      so_ve = com_funcao(%w[automation_view])

      expect(Autonomia::Guide::PorteiroDaAutomacao.recusa('POST autonomia/automacoes/ensaio', so_ve.account_users.first, {})).to be_nil
      expect(Autonomia::Guide::PorteiroDaAutomacao.recusa('POST autonomia/automacoes/:id/ensaio', so_ve.account_users.first, {})).to be_nil
    end
  end

  # #4082 — o pedido da bateria que voltava recusado: o e-mail do formulário vira card, com o que a pessoa escreveu. O
  # formato ensina onde o extrair grava e que o decidir pede dois caminhos; a recusa diz o campo errado, e só ele.
  describe 'o e-mail do formulário vira card' do
    around { |exemplo| with_modified_env(CRM_KANBAN_ENABLED: 'true') { exemplo.run } }

    before do
      account.enable_features!('automacao_motor', 'automacao_ia', 'automacao_gatilhos')
      account.custom_attribute_definitions.create!(attribute_model: 'contact_attribute', attribute_key: 'telefone_do_formulario',
                                                   attribute_display_name: 'Telefone do formulário', attribute_display_type: 'text')
    end

    let(:etapa) { create_crm_pipeline(account: account, user: admin).last }
    let(:do_formulario) do
      extrair = { 'id' => 'dados', 'tipo' => 'extrair', 'le' => ['ultima_mensagem'],
                  'campos' => [{ 'chave' => 'nome', 'descricao' => 'O nome', 'destino' => 'contato.nome' },
                               { 'chave' => 'telefone', 'descricao' => 'O telefone', 'destino' => 'contato.atributos.telefone_do_formulario' }] }
      { 'nome' => 'Formulário', 'chave' => 'formulario', 'descricao' => 'É um envio do formulário do site',
        'passos' => [extrair, { 'id' => 'card', 'tipo' => 'card', 'etapa_id' => etapa.id }] }
    end
    let(:outro) { { 'nome' => 'Outro', 'chave' => 'outro', 'descricao' => 'Newsletter, boleto ou aviso', 'passos' => [] } }

    def corpo(*caminhos)
      filtro = { 'campo' => { '$valor' => 'mensagem.tipo' }, 'op' => 'igual', 'valor' => 'recebida' }
      decidir = { 'id' => 'triagem', 'tipo' => 'decidir', 'le' => ['ultima_mensagem'], 'pergunta' => 'É o formulário?', 'caminhos' => caminhos }
      { 'nome' => 'Formulário vira card',
        'receita' => { 'gatilho' => { 'tipo' => 'mensagem.criada', 'filtros' => [filtro] }, 'passos' => [decidir] } }
    end

    def montar(corpo) = para(admin).executar('POST autonomia/automacoes', { corpo: corpo })

    it 'montada como o formato ensina, é aceita de primeira' do
      resultado = montar(corpo(do_formulario, outro))

      expect(resultado.ok).to be(true), resultado.mensagem.to_s
    end

    it 'com um caminho só, a recusa diz isso e nada dos outros 30 passos' do
      expect { montar(corpo(do_formulario)) }.to raise_error(described_class::CorpoForaDoFormato) { |erro|
        problemas = erro.message.lines.grep(%r{^- /receita})
        expect(problemas.size).to eq(1)
        expect(problemas.first).to include('/receita/passos/0/caminhos: precisa de pelo menos 2 item(ns)')
      }
    end

    it 'com o telefone no destino, a recusa diz onde dá para gravar', :aggregate_failures do
      do_formulario.dig('passos', 0, 'campos', 1)['destino'] = 'contato.telefone'
      resultado = montar(corpo(do_formulario, outro))

      expect(resultado.ok).to be(false)
      expect(resultado.mensagem).to include('contato.telefone', 'contato.nome, empresa.nome')
    end
  end

  # O desfazer do Guia (#855) vale também aqui: criar some com as versões; ajustar volta a versão anterior.
  describe 'desfazer' do
    let(:execucao) { Autonomia::Guide::Execucao.abrir(account: account, user: admin) }

    def gravando(passo, &) = Autonomia::Guide::Diario.gravando(execucao, passo, &)
    def desfazer = Autonomia::Guide::Desfazer.new(execucao: execucao.reload, user: admin).perform

    it 'desfazer a criação apaga a automação e as versões dela', :aggregate_failures do
      id = gravando(0) { criar }.registro

      relatorio = desfazer

      expect(relatorio['conflitos']).to eq([])
      expect(Autonomia::Automacao::Definicao.exists?(id)).to be(false)
      expect(Autonomia::Automacao::Versao.where(automacao_id: id)).to be_empty
    end

    it 'desfazer o ajuste volta a versão anterior', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)
      anterior = automacao.versao_ativa_id
      gravando(0) do
        para(admin).executar('PATCH autonomia/automacoes/:id',
                             { caminho: { id: automacao.id }, corpo: { 'receita' => outra_receita, 'base_versao_id' => anterior } })
      end

      relatorio = desfazer

      expect(relatorio['conflitos']).to eq([])
      expect(automacao.reload.versao_ativa_id).to eq(anterior)
      expect(automacao.versoes.count).to eq(1)
    end

    it 'alguém salvou depois do ajuste: o desfazer avisa e não tira a versão de ninguém', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)
      gravando(0) do
        para(admin).executar('PATCH autonomia/automacoes/:id',
                             { caminho: { id: automacao.id }, corpo: { 'receita' => outra_receita, 'base_versao_id' => automacao.versao_ativa_id } })
      end
      depois = automacao.reload.salvar_versao!(receita: receita, autor: admin, base: automacao.versao_ativa_id)

      relatorio = desfazer

      expect(relatorio['conflitos'].pluck('motivo')).to include('changed_after', 'versao_mais_nova')
      expect(relatorio['conflitos'].pluck('texto')).to include(I18n.t('autonomia.guide.undo.conflitos.versao_mais_nova'))
      expect(automacao.reload.versao_ativa_id).to eq(depois.id)
      expect(automacao.versoes.count).to eq(3)
    end

    it 'a automação que a pessoa já ligou não some com o desfazer da criação', :aggregate_failures do
      id = gravando(0) { criar }.registro
      automacao = Autonomia::Automacao::Definicao.find(id)
      automacao.assumir_e_religar!(admin, versao_id: automacao.versao_ativa_id)

      relatorio = desfazer

      expect(relatorio['conflitos'].pluck('motivo')).to include('automacao_ja_ligada')
      expect(automacao.reload.versao_ativa).to be_present
      expect(automacao.ativa).to be(true)
    end

    it 'desfazer o ajuste depois que a pessoa ligou: a versão que ela ligou fica', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)
      gravando(0) do
        para(admin).executar('PATCH autonomia/automacoes/:id',
                             { caminho: { id: automacao.id }, corpo: { 'receita' => outra_receita, 'base_versao_id' => automacao.versao_ativa_id } })
      end
      ligada = automacao.reload.versao_ativa_id
      automacao.assumir_e_religar!(admin, versao_id: ligada)

      relatorio = desfazer

      expect(relatorio['conflitos'].pluck('motivo')).to include('automacao_ja_ligada')
      expect(relatorio['conflitos'].pluck('texto')).to include(I18n.t('autonomia.guide.undo.conflitos.automacao_ja_ligada'))
      expect(automacao.reload.versao_ativa_id).to eq(ligada)
      expect(automacao.ativa).to be(true)
    end

    # Defesa em profundidade: mesmo que um desligar entre no caderno, o desfazer não religa.
    it 'o desfazer nunca religa: a automação desligada continua desligada', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)
      automacao.assumir_e_religar!(admin, versao_id: automacao.versao_ativa_id)
      gravando(0) { automacao.desligar! }

      relatorio = desfazer

      expect(relatorio['conflitos'].pluck('motivo')).to eq(['ficou_desligada'])
      expect(relatorio['conflitos'].first['texto']).to eq(I18n.t('autonomia.guide.undo.conflitos.ficou_desligada'))
      expect(automacao.reload.ativa).to be(false)
    end

    # #4085: ajustar o bloco pausa a automação que outra pessoa ligou. Desfeito o ajuste, ela volta a rodar por essa
    # pessoa, só se tudo o que ela usa está como estava.
    describe 'a automação que o ajuste de um bloco pausou' do
      let(:quem_ligou) { create_crm_agent(account: account, name: 'Quem ligou').first }
      let(:outro_bloco) { novo_bloco }
      let(:bloco) { novo_bloco }
      let(:automacao) do
        create(:autonomia_automacao, account: account, nome: 'Lembrete da casa').tap do |definicao|
          passos = [bloco, outro_bloco].map { |usado| { 'id' => "usar_#{usado.id}", 'tipo' => 'usar_bloco', 'bloco_id' => usado.id } }
          definicao.salvar_versao!(receita: receita.merge('passos' => passos), autor: quem_ligou)
          definicao.assumir_e_religar!(quem_ligou, versao_id: definicao.versao_ativa_id)
        end
      end

      before do
        account.enable_features!('automacao_passos_novos')
        quem_ligou.account_users.find_by(account: account).update!(role: :administrator)
        automacao.reload
        gravando(0) do
          para(admin).executar('PATCH autonomia/automacoes/:id',
                               { caminho: { id: bloco.id }, corpo: { 'receita' => outra_receita, 'base_versao_id' => bloco.versao_ativa_id } })
        end
      end

      def novo_bloco
        create(:autonomia_automacao, account: account, bloco: true).tap { |definicao| definicao.salvar_versao!(receita: receita, autor: admin) }
      end

      def expect_continuar_pausada(relatorio)
        texto = I18n.t('autonomia.guide.undo.conflitos.ficou_pausada', nome: 'Lembrete da casa')
        expect(relatorio['conflitos']).to include(a_hash_including('motivo' => 'ficou_pausada', 'id' => automacao.id, 'texto' => texto))
        expect(automacao.reload.ativa).to be(false)
      end

      it 'volta a rodar por quem a ligou, e o que venceu na pausa não sai atrasado', :aggregate_failures do
        expect(automacao.reload.ativa).to be(false)
        ligada_antes = automacao.ligada_em

        relatorio = desfazer

        expect(relatorio['conflitos']).to eq([])
        expect(automacao.reload).to have_attributes(ativa: true, ligada_por_id: quem_ligou.id)
        expect(automacao.ligada_em).to be > ligada_antes
        expect(bloco.reload.versoes.count).to eq(1)
      end

      it 'fica pausada quando alguém mexeu nela depois', :aggregate_failures do
        automacao.reload.salvar_versao!(receita: automacao.versao_ativa.receita, autor: quem_ligou)

        expect_continuar_pausada(desfazer)
      end

      it 'fica pausada quando o bloco não voltou, porque alguém salvou por cima', :aggregate_failures do
        bloco.reload.salvar_versao!(receita: receita, autor: admin)

        expect_continuar_pausada(desfazer)
      end

      it 'fica pausada quando outro bloco que ela usa mudou no meio', :aggregate_failures do
        outro_bloco.reload.salvar_versao!(receita: outra_receita, autor: admin)

        expect_continuar_pausada(desfazer)
      end

      # O caderno grava a pausa um instante depois dela: a versão salva nesse meio também conta como mudança.
      it 'fica pausada quando outro bloco mudou entre a pausa e a anotação dela', :aggregate_failures do
        execucao.mudancas.update_all(created_at: 1.minute.from_now) # rubocop:disable Rails/SkipsModelValidations
        outro_bloco.reload.salvar_versao!(receita: outra_receita, autor: admin)

        expect_continuar_pausada(desfazer)
      end

      # Outra execução ajustou o outro bloco e foi desfeita agora, com a automação já pausada.
      def outro_bloco_desfeito!(ajustado_em)
        outra = Autonomia::Guide::Execucao.abrir(account: account, user: admin)
        outra.mudancas.create!(passo: 0, ordem: 1, tabela: 'autonomia_automacoes', record_type: 'Autonomia::Automacao::Definicao',
                               record_id: outro_bloco.id, operacao: 'update', created_at: ajustado_em,
                               antes: { 'versao_ativa_id' => outro_bloco.versao_ativa_id }, depois: { 'versao_ativa_id' => 0 })
        outra.update!(desfeita_em: Time.current)
      end

      it 'fica pausada quando outro bloco voltou a uma versão de antes da pausa', :aggregate_failures do
        outro_bloco_desfeito!(1.hour.ago)

        expect_continuar_pausada(desfazer)
      end

      it 'volta a rodar quando outro bloco mudou e voltou durante a pausa', :aggregate_failures do
        outro_bloco_desfeito!(Time.current)

        expect(desfazer['conflitos']).to eq([])
        expect(automacao.reload.ativa).to be(true)
      end

      it 'o cartão deixa de pedir para ligar quando alguém já ligou', :aggregate_failures do
        outro_bloco.reload.salvar_versao!(receita: outra_receita, autor: admin)
        expect_continuar_pausada(desfazer)
        automacao.assumir_e_religar!(admin, versao_id: automacao.versao_ativa_id)

        conflito = execucao.reload.resumo['relatorio']['conflitos'].find { |item| item['motivo'] == 'ficou_pausada' }
        expect(conflito).to include('ligada' => true, 'nome' => 'Lembrete da casa')
      end

      it 'a memória do Guia também deixa de dizer que faltou uma parte', :aggregate_failures do
        execucao.registrar_passo(acao: 'PATCH autonomia/automacoes/:id', frase: 'Ajustar o bloco', feito: true)
        conversa = Autonomia::Guide::Conversa.create!(account: account, user: admin, titulo: 'blocos')
        Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'ajusta o bloco', tela: nil)
                               .update!(execucao: execucao)
        feitos = -> { Autonomia::Guide::Memorias::Feitos.new(account: account, user: admin).bloco }
        outro_bloco.reload.salvar_versao!(receita: outra_receita, autor: admin)
        desfazer
        expect(feitos.call).to include('voltou só uma parte')

        automacao.reload.assumir_e_religar!(admin, versao_id: automacao.versao_ativa_id)

        expect(feitos.call).to include('Ajustar o bloco (feito; depois, desfeito)')
      end

      it 'quem salvou a automação no instante do desfazer ganha' do
        expect(automacao.reload.religar_como_antes!(1.minute.ago) { true }).to be(false)
      end

      it 'fica pausada quando quem a ligou perdeu o acesso', :aggregate_failures do
        quem_ligou.account_users.find_by(account: account).update!(role: :agent)

        expect_continuar_pausada(desfazer)
      end

      it 'a que alguém já ligou de novo segue ligada', :aggregate_failures do
        automacao.reload.assumir_e_religar!(admin, versao_id: automacao.versao_ativa_id)

        desfazer

        expect(automacao.reload).to have_attributes(ativa: true, ligada_por_id: admin.id)
      end
    end
  end

  describe 'ligar' do
    let(:ligar) { 'POST autonomia/automacoes/:id/ligar' }

    def dados_de_ligar(automacao, versao_id = automacao.versao_ativa_id)
      { caminho: { id: automacao.id }, corpo: { 'versao_id' => versao_id }, descricao: 'Ligar o lembrete' }
    end

    # Ligar não tem desfazer: o executar_acao recusa e só o cartão (propor_acao) liga, com o aviso de como parar.
    it 'o Guia liga só pelo cartão, na versão que a pessoa viu, e em nome de quem confirmou', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)
      dados = dados_de_ligar(automacao)

      expect(para(admin).catalogo).to include(ligar)
      expect { para(admin).conferir!(ligar, dados) }
        .to raise_error(described_class::Recusada, I18n.t('autonomia.guide.needs_confirmation'))
      expect(automacao.reload.ativa).to be(false)
      expect(para(admin).descrever(ligar, dados)[:aviso]).to eq(I18n.t('autonomia.guide.automacao_ligar_vale_agora'))

      expect(para(admin).executar(ligar, dados).ok).to be(true)
      expect(automacao.reload.ativa).to be(true)
      expect(automacao.ligada_por).to eq(admin)
    end

    it 'o cartão de ligar diz qual automação', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)

      expect(para(admin).descrever(ligar, dados_de_ligar(automacao))[:detalhe]).to include('Lembrete')
    end

    # Quem liga assume os passos da versão: se outra pessoa salvou, o cartão diz quem e quando, no fuso da conta.
    it 'versão salva por outra pessoa: o aviso de ligar diz quem salvou e quando', :aggregate_failures do
      account.update!(custom_attributes: account.custom_attributes.to_h.merge('timezone' => 'America/Cuiaba'))
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)
      outra_pessoa = com_funcao(%w[automation_view automation_manage])
      travel_to(Time.utc(2026, 11, 10, 15, 30)) do
        automacao.salvar_versao!(receita: outra_receita, autor: admin, base: automacao.versao_ativa_id)
      end
      dados = dados_de_ligar(automacao.reload)

      esperado = "#{I18n.t('autonomia.guide.automacao_ligar_vale_agora')} " \
                 "#{I18n.t('autonomia.guide.automacao_versao_de_outra_pessoa', nome: admin.name, quando: '10/11/2026 11:30')}"
      expect(para(outra_pessoa).descrever(ligar, dados)[:aviso]).to eq(esperado)
      expect(para(admin).descrever(ligar, dados)[:aviso]).to eq(I18n.t('autonomia.guide.automacao_ligar_vale_agora'))
    end

    it 'pela ferramenta do Guia (sem o cartão), ligar é recusado e nada liga', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)
      contexto = Autonomia::Guide::Contexto.new(account: account, user: admin)

      expect { contexto.executar(ligar, dados_de_ligar(automacao)) }
        .to raise_error(described_class::Recusada, I18n.t('autonomia.guide.needs_confirmation'))
      expect(contexto.execucao).to be_nil
      expect(automacao.reload.ativa).to be(false)
    end

    it 'a versão velha não liga: volta "outra pessoa salvou"', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)
      vista = automacao.versao_ativa_id
      automacao.salvar_versao!(receita: outra_receita, autor: admin, base: vista)

      resultado = para(admin).executar(ligar, dados_de_ligar(automacao, vista))

      expect(resultado.ok).to be(false)
      expect(resultado.mensagem).to eq(I18n.t('autonomia.automacao.editor.versao_mudou'))
      expect(automacao.reload.ativa).to be(false)
    end

    it 'sem a chave de mexer em automações, ligar é recusado', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)
      so_ve = com_funcao(%w[automation_view])

      expect { para(so_ve).descrever(ligar, dados_de_ligar(automacao)) }
        .to raise_error(described_class::Recusada, I18n.t('autonomia.guide.automation_manage_only'))
      expect { para(so_ve).executar(ligar, dados_de_ligar(automacao)) }
        .to raise_error(described_class::Recusada, I18n.t('autonomia.guide.automation_manage_only'))
      expect(para(com_funcao(%w[automation_view automation_manage])).executar(ligar, dados_de_ligar(automacao)).ok).to be(true)
      expect(automacao.reload.ativa).to be(true)
    end

    it 'sem a porta, nem o administrador liga pelo Guia', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)
      account.disable_features!('automacao_porta')

      expect { para(admin).executar(ligar, dados_de_ligar(automacao)) }
        .to raise_error(described_class::Recusada, I18n.t('autonomia.guide.automacao_sem_porta'))
      expect(automacao.reload.ativa).to be(false)
    end

    # Desligar não tem desfazer (desfazer religaria sem "assumir"): vai pela confirmação, com o aviso de onde religar.
    it 'desligar o Guia pode, com a confirmação da pessoa e sem desfazer', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)
      automacao.assumir_e_religar!(admin, versao_id: automacao.versao_ativa_id)
      desligar = 'POST autonomia/automacoes/:id/desligar'
      dados = { caminho: { id: automacao.id }, corpo: {}, descricao: 'Desligar o lembrete' }

      expect { para(admin).conferir!(desligar, dados) }
        .to raise_error(described_class::Recusada, I18n.t('autonomia.guide.needs_confirmation'))
      expect(para(admin).descrever(desligar, dados)[:aviso]).to eq(I18n.t('autonomia.guide.automacao_desligar_sem_desfazer'))
      expect(para(admin).executar(desligar, dados).ok).to be(true)
      expect(automacao.reload.ativa).to be(false)
    end
  end

  describe 'cabeçalho' do
    def cabecalho(rota, parametros = {}, account_user: account.account_users.find_by(user: admin))
      Autonomia::Guide::Cabecalho.call(account: account.reload, role: account_user&.role || 'agent', route_context: rota,
                                       route_params: parametros, account_user: account_user)
    end

    it 'com as flags, diz o motor e, na tela da automação, a versão atual', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)

      expect(cabecalho('automacoes_nova')).to include('Motor das automações desta conta: novo')
      expect(cabecalho('automacoes_guia_editar', { 'id' => automacao.id }))
        .to include("Registro aberto na tela: automação id=#{automacao.id}, versão atual id=#{automacao.versao_ativa_id}.")
    end

    it 'quem não pode ver automações não recebe a versão nem se está ligada', :aggregate_failures do
      automacao = Autonomia::Automacao::Definicao.find(criar.registro)
      _agente, sem_chave = create_crm_agent(account: account, name: 'Agente sem chave')

      texto = cabecalho('automacoes_guia_editar', { 'id' => automacao.id }, account_user: sem_chave)

      expect(texto).not_to include('versão atual')
      expect(texto).to include("Registro aberto na tela: id=#{automacao.id}.")
      expect(cabecalho('automacoes_guia_editar', { 'id' => automacao.id }, account_user: nil)).not_to include('versão atual')
    end

    it 'sem a porta, o cabeçalho é o de antes' do
      account.disable_features!('automacao_porta')

      regra = create(:automation_rule, account: account)

      texto = cabecalho('automacoes_editar', { 'id' => regra.id })

      expect(texto).not_to include('Motor das automações')
      expect(texto).not_to include('regra antiga')
      expect(texto).to include("Tela atual: automacoes_editar. Registro aberto na tela: id=#{regra.id}. ")
    end

    # #3103: com a porta, a regra antiga ainda abre na tela de sempre, e o Guia a ajusta ali (automation_rules).
    it 'com a porta, a regra antiga aberta vem dita como antiga, com o estado dela', :aggregate_failures do
      regra = create(:automation_rule, account: account, active: false)

      texto = cabecalho('automacoes_editar', { 'id' => regra.id })

      expect(texto).to include("Registro aberto na tela: regra antiga de automação id=#{regra.id} (automation_rules), desligada.")
      expect(texto).to include('Motor das automações desta conta: novo')
      regra.update!(active: true)
      expect(cabecalho('automacoes_editar', { 'id' => regra.id })).to include("id=#{regra.id} (automation_rules), ligada.")
    end

    it 'regra antiga de outra conta, ou para quem não vê automações, fica só com o id', :aggregate_failures do
      alheia = create(:automation_rule, account: create(:account))
      propria = create(:automation_rule, account: account)
      _agente, sem_chave = create_crm_agent(account: account, name: 'Agente sem chave')

      expect(cabecalho('automacoes_editar', { 'id' => alheia.id })).not_to include('regra antiga')
      expect(cabecalho('automacoes_editar', { 'id' => alheia.id })).to include("Registro aberto na tela: id=#{alheia.id}.")
      expect(cabecalho('automacoes_editar', { 'id' => propria.id }, account_user: sem_chave)).not_to include('regra antiga')
    end

    it 'automação de outra conta não entra no cabeçalho; a da conta entra', :aggregate_failures do
      outra = create(:account)
      alheia = Autonomia::Automacao::Definicao.create!(account: outra, nome: 'x', origem: 'manual')
      propria = Autonomia::Automacao::Definicao.find(criar.registro)

      expect(cabecalho('automacoes_guia_editar', { 'id' => propria.id })).to include("automação id=#{propria.id}, versão atual")
      expect(cabecalho('automacoes_guia_editar', { 'id' => alheia.id })).not_to include('versão atual')
    end
  end

  describe 'formato' do
    it 'a receita leva o esquema, e o ajuste leva base_versao_id', :aggregate_failures do
      criacao = Autonomia::Guide::Formatos.para('POST autonomia/automacoes')
      ajuste = Autonomia::Guide::Formatos.para('PATCH autonomia/automacoes/:id')

      expect(criacao.dig('campos', 'receita', 'esquema')).to eq(Autonomia::Automacao::Receita::ESQUEMA)
      expect(ajuste.dig('campos', 'receita', 'esquema_de')).to eq('Autonomia::Automacao::Versao#receita')
      expect(ajuste['campos']).to include('base_versao_id')
    end

    it 'o resumo da receita ensina a descer, e cada pedaço sai pelo caminho', :aggregate_failures do
      resumo = ->(campo) { Autonomia::Guide::Formatos.resumo_para_o_modelo('POST autonomia/automacoes', campo: campo) }

      expect(resumo.call('receita')).to include('"receita.gatilho"', '"receita.passos"')
      expect(resumo.call('receita.passos')).to include('tipo = mensagem', 'tipo = esperar')
      expect(resumo.call('receita.passos.mensagem')).to include('texto', 'Partes citadas')
      expect(resumo.call('receita.gatilho.tipo')).to include('conversa.criada', 'mensagem.criada')
      expect(resumo.call('receita.condicao')).to include('igual')
    end

    # #4082 — 8 das 10 idas ao modelo iam para descer o esquema pedaço por pedaço; não sobrava ida para criar e ligar.
    it 'a primeira consulta traz a receita inteira, dentro do que a ferramenta devolve', :aggregate_failures do
      limite = Autonomia::Agents::Tools::Bound::MAX_OUTPUT_CHARS
      operador = Autonomia::Guide::Contexto.new(account: account, user: admin)
      ['POST autonomia/automacoes', 'PATCH autonomia/automacoes/:id'].each do |acao|
        texto = Autonomia::Agents::Tools::Native::GuiaFormato.new(agent: nil, params: { 'acao' => acao }, operador: operador).call

        expect(texto.size).to be <= limite
        expect(texto).to include('nome: ', 'mensagem.criada', '- condicao: ', '- rodizio ', 'no_horario (bool)', 'labels/alterar {por, tirar}')
      end
    end

    it 'o pedaço pedido e a recusa seguem curtos', :aggregate_failures do
      expect(Autonomia::Guide::Formatos.para_montar('POST autonomia/automacoes', campo: 'receita.gatilho.selecao')).to include('situacao')
      expect(Autonomia::Guide::Formatos.resumo_para_o_modelo('POST autonomia/automacoes').size).to be <= Autonomia::Guide::Formatos::Resumo::TETO
    end

    it 'o corpo fora do esquema da receita é recusado antes de chamar a plataforma' do
      errada = { 'nome' => 'x', 'receita' => { 'gatilho' => { 'tipo' => 'nao_existe' }, 'passos' => [] } }

      expect { para(admin).executar('POST autonomia/automacoes', { corpo: errada }) }
        .to raise_error(described_class::CorpoForaDoFormato)
    end
  end
end

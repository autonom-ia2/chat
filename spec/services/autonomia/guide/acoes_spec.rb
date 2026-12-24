require 'rails_helper'

RSpec.describe Autonomia::Guide::Acoes do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }

  def para(usuario)
    described_class.new(account: conta, user: usuario)
  end

  def responder(codigo, corpo = '{}')
    resposta = instance_double(Net::HTTPResponse, code: codigo, body: corpo)
    capturada = nil
    allow(Net::HTTP).to receive(:start) do |_host, _porta, _opcoes, &bloco|
      http = instance_double(Net::HTTP)
      allow(http).to receive(:request) do |req|
        capturada = req
        resposta
      end
      bloco.call(http)
    end
    -> { capturada }
  end

  describe 'o catálogo' do
    # Lista escrita à mão nunca vira a plataforma: três ações não são a
    # plataforma, do mesmo jeito que cinco assuntos não eram a leitura.
    it 'nasce do roteador e cobre a plataforma inteira' do
      expect(para(admin).catalogo.size).to be > 400
      expect(para(admin).catalogo).to include('POST crm/pipelines', 'POST labels', 'PATCH inboxes/:id')
    end

    # Decisão do Rodrigo em 20/09/2026: o administrador pede tudo que ele mesmo
    # pode fazer na conta dele. Não há área bloqueada — o que protege é ele ler o
    # pedido literal e confirmar, e a plataforma aplicar a permissão real.
    # A lista do que não tem desfazer (#855) é escrita à mão: uma rota renomeada
    # deixaria a ação sem confirmação, calada. Toda entrada tem que existir.
    it 'só lista como sem desfazer ações que existem no catálogo, uma vez cada', :aggregate_failures do
      expect(described_class::SEM_DESFAZER - para(admin).catalogo).to be_empty
      expect(described_class::SEM_DESFAZER.tally.select { |_acao, vezes| vezes > 1 }).to be_empty
    end

    # #2896: o caderno do desfazer só enxerga o que passa por callback de model, e a conferência de "Trazer minha
    # lista" grava com update_all, anexo e job. Toda escrita dela pede confirmação. O "Desfazer" de uma lista também:
    # apaga pessoas e esvazia campos em lote, num job, e não tem desfazer do desfazer.
    it 'toda escrita de "Trazer minha lista" pede confirmação', :aggregate_failures do
      do_trazer = [
        'POST relacionamentos/trazer/leituras', 'POST relacionamentos/trazer/leituras/:id/trazer',
        'PATCH relacionamentos/trazer/leituras/:id/respostas',
        'PATCH relacionamentos/trazer/leituras/:leitura_id/colunas/:indice', 'PUT relacionamentos/trazer/leituras/:leitura_id/colunas/:indice',
        'PATCH relacionamentos/trazer/leituras/:leitura_id/linhas/:linha', 'PUT relacionamentos/trazer/leituras/:leitura_id/linhas/:linha',
        'POST relacionamentos/trazer/leituras/:leitura_id/linhas/:linha/deixar_de_fora',
        'POST relacionamentos/trazer/leituras/:leitura_id/linhas/:linha/reabrir',
        'POST relacionamentos/trazer/listas/:id/desfazer'
      ]

      expect(described_class::SEM_DESFAZER).to include(*do_trazer)
      expect(do_trazer.map { |acao| para(admin).desfazivel?(acao) }).to eq([false] * 10)
      # Não sobra escrita do Trazer no catálogo sem confirmação.
      expect(para(admin).catalogo.select { |acao| acao.include?(' relacionamentos/trazer/') }).to match_array(do_trazer)
    end

    # #4010: o "Tentar de novo" dos comentários manda o privado a todas as pessoas recusadas do post, e mensagem mandada não volta.
    it 'mandar a todos os recusados, ou a todos os que pediram o material (#4039), pede confirmação' do
      %w[mandar_de_novo mandar_a_quem_pediu].each do |acao|
        expect(para(admin).desfazivel?("POST seus_posts/posts/:post_id/cuidado/#{acao}")).to be(false)
        expect(para(admin).desfazivel?("POST crm/meta_ads_connection/ads/:ad_id/cuidado/#{acao}")).to be(false)
      end
    end

    # #1809: "Excluir para sempre" da Lixeira do e-mail apaga a conversa num job; o Guia pede confirmação.
    it 'excluir para sempre da Lixeira do e-mail pede confirmação, mover de pasta não' do
      expect(para(admin).desfazivel?('DELETE conversa_canal/pastas_do_email/:conversation_id')).to be(false)
      expect(para(admin).desfazivel?('PUT conversa_canal/pastas_do_email/:conversation_id')).to be(true)
    end

    # #2096: excluir de vez exige a confirmação digitada pela pessoa; o Guia não propõe (ele a preencheria sozinho).
    # Arquivar continua com desfazer.
    it 'deixa excluir de vez só na tela, e arquivar no catálogo', :aggregate_failures do
      excluir_de_vez = ['POST crm/cards/permanent_delete', 'POST crm/pipelines/:id/permanent_delete',
                        'POST crm/contacts/:contact_id/permanent_delete']
      rotas = Rails.application.routes.routes.map { |rota| Autonomia::Guide::Rotas.recurso(rota.path.spec.to_s.sub('(.:format)', '')) }
      expect(rotas).to include(*excluir_de_vez.map { |acao| acao.split(' ', 2).last })

      expect(para(admin).catalogo).not_to include(*excluir_de_vez)
      expect(Autonomia::Guide::Formatos::RotasDeEscrita.todas.map(&:acao)).not_to include(*excluir_de_vez)
      expect(para(admin).desfazivel?('DELETE crm/cards/:id')).to be(true)
      I18n.with_locale(:pt_BR) do
        expect { para(admin).conferir!('POST crm/cards/permanent_delete', {}) }
          .to raise_error(described_class::Recusada, /Excluir de vez só se faz na tela/)
      end
    end

    # #2096 (decisão do Rodrigo, 23/10): excluir contato só na tela; com a flag crm_arquivados, anonimiza os cards e
    # cancela as reuniões futuras, com aviso ao cliente.
    it 'deixa excluir contato só na tela', :aggregate_failures do
      expect(described_class::SO_NA_TELA).to include('DELETE contacts/:id' => 'contact_delete')
      expect(described_class::SO_NA_TELA).to include('POST relacionamentos/apagar' => 'contact_delete')
      expect(para(admin).catalogo).not_to include('DELETE contacts/:id')
      expect(Autonomia::Guide::Formatos::RotasDeEscrita.todas.map(&:acao)).not_to include('DELETE contacts/:id')
      I18n.with_locale(:pt_BR) do
        expect { para(admin).conferir!('DELETE contacts/:id', {}) }
          .to raise_error(described_class::Recusada, 'Excluir contato só se faz na tela: Contatos › abra o contato › Excluir contato.')
      end
    end

    # #2858 F7 (revisor, 12/11): o Experimente da vitrine faz consulta de verdade, e no card Premium usa as grátis do mês
    # e, depois delas, cobra com o clique no preço (`confirmou_preco`). O Guia nunca manda esse clique: o teste é só na
    # tela.
    it 'deixa o Experimente das ferramentas prontas só na tela', :aggregate_failures do
      acao = 'POST autonomia/ferramentas_prontas/experimentar'
      expect(described_class::SO_NA_TELA).to include(acao => 'ready_tool_test')
      expect(para(admin).catalogo).not_to include(acao)
      expect(Autonomia::Guide::Formatos::RotasDeEscrita.todas.map(&:acao)).not_to include(acao)
      I18n.with_locale(:pt_BR) do
        expect { para(admin).conferir!(acao, { 'fonte' => 'certidoes_empresa', 'valor' => 'x', 'confirmou_preco' => true }) }
          .to raise_error(described_class::Recusada,
                          'O teste de uma ferramenta pronta só se faz na tela: No automático › Ferramentas prontas › abra o ' \
                          'cartão › Experimente.')
      end
    end

    # Revisor (ALTO 1, 12/11): o acompanhamento do pedido do Experimente Premium também é só da tela. O Guia nem lê.
    it 'deixa fora do Guia a leitura do pedido do Experimente', :aggregate_failures do
      leitura = 'autonomia/ferramentas_prontas/experimentar/:pedido'
      expect(described_class::SO_NA_TELA).to include("GET #{leitura}" => 'ready_tool_test')
      expect(Autonomia::Guide::Consulta.new(account: conta, user: admin).catalogo).not_to include(leitura)
      expect(Autonomia::Guide::Formatos::RotasDeLeitura.todas.map(&:acao)).not_to include(leitura)
      expect(Autonomia::Guide::Consulta.new(account: conta, user: admin).ler(leitura, { 'pedido' => SecureRandom.uuid }))
        .to eq('Não sei consultar isso.')
    end

    # Dinheiro da conta na plataforma nunca entra no catálogo do Guia.
    it 'deixa de fora plano, cobrança e créditos', :aggregate_failures do
      catalogo = para(admin).catalogo.join(' ')

      %w[checkout subscription topup billing].each { |palavra| expect(catalogo).not_to include(palavra) }
    end

    # #1586: o aceite do dono para o sistema criar modelos só vale dado na tela, onde o texto do aviso é mostrado.
    it 'deixa de fora o que só se faz na tela, também no formato das ações', :aggregate_failures do
      expect(described_class::SO_NA_TELA.keys).to include('POST whatsapp_template_consent')
      expect(para(admin).catalogo).not_to include('POST whatsapp_template_consent')
      expect(Autonomia::Guide::Formatos::RotasDeEscrita.todas.map(&:acao)).not_to include('POST whatsapp_template_consent')
      I18n.with_locale(:pt_BR) do
        expect { para(admin).conferir!('POST whatsapp_template_consent', {}) }
          .to raise_error(described_class::Recusada, 'Isto só se faz na tela: Modelos › Autorização.')
      end
    end

    it 'não esconde área nenhuma do administrador' do
      expect(para(admin).catalogo).to include('POST campaigns', 'POST webhooks', 'DELETE inboxes/:id')
    end
  end

  describe 'antes de confirmar' do
    # A frase pode suavizar ou errar um valor; os valores exatos não. Os dois
    # aparecem — mas em linguagem de gente, não em rota HTTP.
    it 'mostra os valores que vão mudar, sem rota nem jargão', :aggregate_failures do
      texto = para(admin).descrever('POST crm/pipelines',
                                    { descricao: 'Criar o funil Comercial.', corpo: { name: 'Comercial' } })

      expect(texto[:frase]).to eq('Criar o funil Comercial.')
      expect(texto[:detalhe]).to eq("#{I18n.t(%(autonomia.guide.fields.name))}: Comercial")
    end

    # #4167: o cartão mostrava "true" para quem ia confirmar.
    it 'escreve sim e não no idioma de quem lê', :aggregate_failures do
      pedido = { descricao: 'Mudar a etiqueta.', corpo: { title: 'vip', show_on_sidebar: false } }

      I18n.with_locale(:pt_BR) { expect(para(admin).descrever('POST labels', pedido)[:detalhe]).to end_with(': Não') }
      I18n.with_locale(:en) { expect(para(admin).descrever('POST labels', pedido)[:detalhe]).to end_with(': No') }
    end

    # Em 20/09/2026 a tela mostrava "POST /api/v1/accounts/16/crm/pipelines" para
    # o usuário. Lixo técnico, e estrutura interna exposta à toa.
    it 'nunca mostra endpoint, verbo HTTP ou JSON para quem usa', :aggregate_failures do
      texto = para(admin).descrever('POST crm/pipelines',
                                    { descricao: 'Criar o funil Comercial.', corpo: { name: 'Comercial' } })
      tudo = texto.values.compact.join(' ')

      expect(tudo).not_to include('/api/')
      expect(tudo).not_to include('POST')
      expect(tudo).not_to include('{')
    end

    it 'avisa quando a ação não tem volta' do
      texto = para(admin).descrever('DELETE labels/:id', { caminho: { id: 7 }, descricao: 'Apagar a etiqueta 7.' })

      expect(texto[:aviso]).to eq(I18n.t('autonomia.guide.irreversible'))
    end

    # A pessoa confere o que vai sumir: "Etiqueta: antiga", nunca "Registro: 7".
    it 'diz o que é o registro, e o nome dele', :aggregate_failures do
      etiqueta = create(:label, account: conta, title: 'antiga')
      detalhe = ->(acao, id) { para(admin).descrever(acao, { caminho: { id: id }, descricao: 'Apagar.' })[:detalhe] }
      tipo = ->(chave) { I18n.t("autonomia.guide.records.#{chave}") }

      expect(detalhe.call('DELETE labels/:id', etiqueta.id)).to eq("#{tipo.call('label')}: antiga")
      expect(detalhe.call('DELETE labels/:id', 0)).to eq("#{tipo.call('label')}: 0")
      expect(detalhe.call('DELETE conversations/:id', 42)).to eq("#{tipo.call('conversation')}: 42")
    end

    # Apagar um funil mexe nos cards, e o cartão mostrava o nome do card de mesmo número.
    it 'mostra o registro da rota, nunca o de outra tabela com o mesmo número' do
      funil = Crm::Pipeline.create!(account: conta, name: 'Vendas')

      expect(para(admin).descrever('DELETE crm/pipelines/:id', { caminho: { id: funil.id }, descricao: 'Apagar.' })[:detalhe])
        .to eq("#{I18n.t('autonomia.guide.records.crm/pipeline')}: Vendas")
    end

    it 'não inventa aviso em ação que não apaga nada' do
      expect(para(admin).descrever('POST labels', { corpo: { title: 'vip' }, descricao: 'Criar a etiqueta VIP.' })[:aviso]).to be_nil
    end

    # Conta 16 (05/10/2026): ao mudar o assunto de uma automação, o cartão mostrou
    # "Registro: 8 · Conditions: {"values" => [3], ...}" — o id e a estrutura crua.
    describe 'ação com registro e dados compostos' do
      let(:regra) { create(:automation_rule, account: conta, name: 'Novo lead Chat2You') }
      let(:caixa) { create(:inbox, account: conta) }
      let(:condicoes) do
        [{ attribute_key: 'inbox_id', filter_operator: 'equal_to', values: [caixa.id], query_operator: 'AND' },
         { attribute_key: 'mail_subject', filter_operator: 'contains', values: ['Chat2You'], query_operator: nil }]
      end

      def descrever_mudanca(id)
        para(admin).descrever('PATCH automation_rules/:id',
                              { caminho: { id: id }, descricao: 'Mudar o assunto.',
                                corpo: { conditions: condicoes, description: 'Leads do formulário' } })
      end

      it 'mostra o registro pelo nome e nunca a estrutura crua', :aggregate_failures do
        texto = descrever_mudanca(regra.id)

        expect(texto[:detalhe]).to eq("#{I18n.t('autonomia.guide.records.automation_rule')}: Novo lead Chat2You · " \
                                      "#{I18n.t('autonomia.guide.fields.description')}: Leads do formulário")
        expect(texto[:detalhe]).not_to include('{', '=>', 'attribute_key')
        expect(texto[:ajustes]).to eq(1)
      end

      it 'parâmetro que a rota não declara não vira nome de registro' do
        texto = para(admin).descrever('PATCH automation_rules/:id',
                                      { caminho: { id: regra.id, inbox_id: caixa.id }, descricao: 'Mudar.',
                                        corpo: { description: 'x' } })

        expect(texto[:detalhe]).not_to include(caixa.name)
      end

      it 'registro de outra conta não tem o nome revelado' do
        de_fora = create(:automation_rule, account: create(:account), name: 'Segredo')

        expect(descrever_mudanca(de_fora.id)[:detalhe]).not_to include('Segredo')
      end
    end

    it 'descrever não chama a plataforma' do
      expect(Net::HTTP).not_to receive(:start)

      para(admin).descrever('POST labels', { corpo: { title: 'vip' }, descricao: 'Criar a etiqueta VIP.' })
    end
  end

  describe 'o que recusa' do
    it 'recusa ação fora do catálogo, em vez de tentar adivinhar' do
      expect { para(admin).executar('POST rota_que_nao_existe', { corpo: {} }) }
        .to raise_error(described_class::Recusada, I18n.t('autonomia.guide.unknown_action'))
    end

    # #3117 (decisão do Rodrigo, 22/11): o Guia não recusa pelo papel. Quem decide é a plataforma, pelo token da pessoa.
    it 'não recusa agente comum na descrição: a confirmação dele vai à plataforma como a do admin' do
      agente, = create_crm_agent(account: conta)

      expect(para(agente).descrever('POST labels', { corpo: { title: 'x' }, descricao: 'Criar.' })[:frase]).to eq('Criar.')
    end

    # Rota com `:id` vazio atingiria o registro errado, ou nenhum.
    it 'recusa quando falta o identificador da rota' do
      expect { para(admin).executar('DELETE labels/:id', { caminho: {} }) }
        .to raise_error(described_class::Recusada, I18n.t('autonomia.guide.missing_param', campo: 'id'))
    end

    it 'não chama a plataforma quando recusa' do
      expect(Net::HTTP).not_to receive(:start)

      begin
        para(admin).executar('POST rota_que_nao_existe', {})
      rescue described_class::Recusada
        nil
      end
    end
  end

  # Estes testes NÃO dublam a camada de transporte. A execução passa pela pilha
  # real do Rails — rotas, autenticação por token, controller, Pundit — e o que
  # se verifica é o efeito no banco. Antes eles dublavam `Net::HTTP` e mediam o
  # pedido que EU montava, não o que a plataforma aceita; foi assim que dois
  # defeitos de contrato passaram verdes e quebraram em produção.
  describe 'a execução, contra a aplicação de verdade' do
    it 'cria o registro na conta de quem pediu', :aggregate_failures do
      resultado = para(admin).executar('POST labels', { corpo: { title: 'vip' } })

      expect(resultado.ok).to be(true)
      expect(conta.labels.find_by(title: 'vip')).to be_present
    end

    # O caminho é montado com o id desta conta, sempre. Valor vindo do modelo
    # entra como segmento escapado, nunca como pedaço de rota.
    it 'não alcança registro de outra conta pelo parâmetro' do
      outra_conta, outro_admin = create_account_and_user
      alheia = outra_conta.labels.create!(title: 'defora')

      para(admin).executar('DELETE labels/:id', { caminho: { id: "../../#{outra_conta.id}/labels/#{alheia.id}" } })

      expect(outra_conta.labels.find_by(id: alheia.id)).to be_present
      expect(outro_admin.account_users.first.account_id).to eq(outra_conta.id)
    end

    it 'devolve o motivo da própria plataforma quando ela recusa', :aggregate_failures do
      conta.labels.create!(title: 'repetida')

      resultado = para(admin).executar('POST labels', { corpo: { title: 'repetida' } })

      expect(resultado.ok).to be(false)
      expect(resultado.mensagem).to be_present
    end

    # Se a plataforma nega para a pessoa, nega para o Guia: a permissão é a dela,
    # não uma cópia minha. Aqui o registro é de outra conta, e quem aplica a
    # negativa é o controller real.
    it 'respeita a negativa da plataforma em registro de outra conta' do
      outra_conta, = create_account_and_user
      alheia = outra_conta.labels.create!(title: 'alheia')

      expect(para(admin).executar('DELETE labels/:id', { caminho: { id: alheia.id } }).ok).to be(false)
    end

    # #3117: o Guia faz para quem não administra o que a policy deixa, com o token dele.
    it 'faz para agente comum o que o perfil dele alcança', :aggregate_failures do
      agente, = create_crm_agent(account: conta)
      contato = create(:contact, account: conta, name: 'MARIA SOUZA')

      resultado = para(agente).executar('PATCH contacts/:id', { caminho: { id: contato.id }, corpo: { name: 'Maria Souza' } })

      expect(resultado.ok).to be(true)
      expect(contato.reload.name).to eq('Maria Souza')
    end

    # O que o perfil não alcança, a policy nega (401): a pessoa lê a frase traduzida, nunca o "not authorized" da plataforma,
    # e o motivo cru vai só para o modelo.
    it 'quando a policy nega a agente comum, diz que o perfil não tem permissão', :aggregate_failures do
      agente, = create_crm_agent(account: conta)

      resultado = para(agente).executar('POST labels', { corpo: { title: 'x' } })

      expect(resultado.ok).to be(false)
      expect(resultado.mensagem).to eq(I18n.t('autonomia.guide.not_permitted'))
      expect(conta.labels.find_by(title: 'x')).to be_nil
    end

    it 'não derruba a resposta quando a chamada interna estoura' do
      allow(Autonomia::Guide::ChamadaInterna).to receive(:new).and_raise(StandardError, 'falhou')

      expect(para(admin).executar('POST labels', { corpo: { title: 'vip' } }).ok).to be(false)
    end
  end

  # #536 — quem fez, o quê, quando, e que foi PELO GUIA. Em 21/09/2026 uma
  # etiqueta apareceu na conta 16 e ninguém soube dizer quem criou: o registro
  # era uma linha de log numa máquina que o deploy trocou.
  describe 'o registro na auditoria da conta' do
    def auditorias
      conta.associated_audits.where(action: described_class::AUDITORIA)
    end

    # Etiqueta de propósito: ela NÃO é auditada pelo `audited`. Se o registro
    # dependesse da trilha automática, este teste pegaria o buraco.
    it 'grava quem fez e o que confirmou, na trilha que a tela de Auditoria lê', :aggregate_failures do
      para(admin).executar('POST labels', { corpo: { title: 'vip' }, descricao: 'Criar a etiqueta vip.' })

      registro = auditorias.sole
      expect(registro.user).to eq(admin)
      expect(registro.username).to eq(admin.email)
      expect(registro.audited_changes['frase']).to eq('Criar a etiqueta vip.')
      expect(registro.audited_changes['acao']).to eq('POST labels')
      expect(registro.audited_changes['registro']).to eq(conta.labels.find_by(title: 'vip').id)
    end

    # O que não aconteceu não vira registro de que aconteceu.
    it 'não grava nada quando a plataforma recusa' do
      para(admin).executar('DELETE labels/:id', { caminho: { id: 999_999 }, descricao: 'Apagar a etiqueta x.' })

      expect(auditorias).to be_empty
    end

    # Quando a auditoria roda, a ação JÁ aconteceu. Falhar em registrar não
    # pode virar "não deu certo" para quem pediu — deu.
    it 'não desmente a ação quando a gravação da auditoria falha', :aggregate_failures do
      allow(Audited.audit_class).to receive(:create!).and_raise(ActiveRecord::StatementInvalid, 'caiu')

      resultado = para(admin).executar('POST labels', { corpo: { title: 'vip' }, descricao: 'Criar a etiqueta vip.' })

      expect(resultado.ok).to be(true)
      expect(conta.labels.find_by(title: 'vip')).to be_present
    end
  end
end

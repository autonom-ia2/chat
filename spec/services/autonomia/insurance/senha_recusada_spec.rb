require 'rails_helper'

# #3807 (decisão 13 da #3719): o OK com a senha do Aggilizador recusada só cobra quando o agente voltar a cotar.
# CAMINHO DO DINHEIRO: o aceite gravado não muda; a data em que a cobrança começa é derivada do histórico da senha
# recusada, e cada lugar que lê a cobrança da Cotação (a faixa, o parar, a Cobrança do mês) passa por ela.
RSpec.describe Autonomia::Insurance::SenhaRecusada do
  let(:account) { create(:account) }
  let(:sao_paulo) { ActiveSupport::TimeZone['America/Sao_Paulo'] }
  let(:chave) { Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO }
  let(:recusa) { { 'cause' => 'credential_rejected', 'actor' => 'broker' } }
  let(:conexao) { Autonomia::Insurance::Connection.create!(account: account, username: 'c@x.com', password: 'segredo') }

  before { enable_test_encryption! }

  def em(ano, mes, dia, hora = 12) = sao_paulo.local(ano, mes, dia, hora)

  # O estado que a sincronização grava, e o acompanhamento que ela chama na mesma transação.
  def recusar(quando)
    travel_to(quando) do
      conexao.update!(status: 'auth_required', metadata: { 'last_failure' => recusa, 'fora_desde' => quando.iso8601 })
      described_class.acompanhar!(conexao)
    end
  end

  def voltar(quando)
    travel_to(quando) do
      conexao.update!(status: 'ready', metadata: {}, last_capability_scan_at: quando)
      described_class.acompanhar!(conexao)
    end
  end

  def cobra_desde(dia) = described_class.cobra_desde(account.reload, dia)

  describe '.cobra_desde' do
    it 'sem senha recusada, é o próprio dia' do
      expect(cobra_desde(Date.new(2026, 11, 10))).to eq(Date.new(2026, 11, 10))
    end

    it 'recusada no dia ou antes e ainda recusada: espera (nil)' do
      recusar(em(2026, 11, 10, 15))

      expect(cobra_desde(Date.new(2026, 11, 10))).to be_nil
      expect(cobra_desde(Date.new(2026, 11, 12))).to be_nil
    end

    it 'voltou no dia X, a qualquer hora: começa no dia X' do
      recusar(em(2026, 11, 8))
      voltar(em(2026, 11, 20, 23))

      expect(cobra_desde(Date.new(2026, 11, 10))).to eq(Date.new(2026, 11, 20))
    end

    it 'recusada e consertada antes do dia, ou recusada depois que a cobrança começou: não muda nada' do
      recusar(em(2026, 11, 3))
      voltar(em(2026, 11, 5))
      recusar(em(2026, 11, 15))

      expect(cobra_desde(Date.new(2026, 11, 10))).to eq(Date.new(2026, 11, 10))
    end

    it 'a volta que cai noutra recusa anda de novo' do
      recusar(em(2026, 11, 8))
      voltar(em(2026, 11, 12, 9))
      recusar(em(2026, 11, 12, 18))
      voltar(em(2026, 11, 16))

      expect(cobra_desde(Date.new(2026, 11, 10))).to eq(Date.new(2026, 11, 16))
    end

    it 'a conta que já estava com a senha recusada antes do histórico: vale a conexão de agora' do
      conexao.update!(status: 'auth_required', metadata: { 'last_failure' => recusa, 'fora_desde' => em(2026, 11, 1).iso8601 })

      expect(described_class.periodos(account)).to eq([[em(2026, 11, 1), nil]])
      expect(cobra_desde(Date.new(2026, 11, 10))).to be_nil
    end
  end

  describe '.acompanhar!' do
    it 'abre um período só por queda e fecha quando a conexão volta a ready' do
      recusar(em(2026, 11, 8))
      recusar(em(2026, 11, 9))
      voltar(em(2026, 11, 10))
      voltar(em(2026, 11, 11))

      expect(described_class.periodos(account.reload)).to eq([[em(2026, 11, 8), em(2026, 11, 10)]])
    end

    it 'a senha que cai de novo no mesmo dia em que voltou reabre o período, sem somar outro' do
      recusar(em(2026, 11, 8))
      voltar(em(2026, 11, 12, 9))
      recusar(em(2026, 11, 12, 18))

      expect(described_class.periodos(account.reload)).to eq([[em(2026, 11, 8), nil]])
    end

    it 'o período que terminou antes de todo dia de cobrança sai da lista: ela não cresce com o tempo' do
      recusar(em(2026, 11, 3))
      voltar(em(2026, 11, 5))
      recusar(em(2026, 11, 15))

      expect(described_class.periodos(account.reload)).to eq([[em(2026, 11, 15), nil]])
    end

    it 'outra queda (portal fora, causa nossa) não abre período' do
      conexao.update!(status: 'offline', metadata: { 'last_failure' => { 'cause' => 'timeout', 'actor' => 'platform' } })
      described_class.acompanhar!(conexao)

      expect(described_class.periodos(account.reload)).to eq([])
    end

    it 'desconectar (apagar a conexão) não apaga o histórico' do
      recusar(em(2026, 11, 8))
      voltar(em(2026, 11, 20))
      conexao.destroy!

      expect(cobra_desde(Date.new(2026, 11, 10))).to eq(Date.new(2026, 11, 20))
    end
  end

  describe 'pela sincronização da conexão' do
    let(:recusando_senha) do
      falha = recusa
      Class.new(Autonomia::Insurance::Connector::Client) do
        define_method(:open_session) do |**|
          raise Autonomia::Insurance::Connector::Error.new(:auth_required, 'recusada', { 'failure' => falha })
        end
      end.new
    end

    it 'a senha recusada abre o período; o portal aceitando a senha fecha' do
      travel_to(em(2026, 11, 8)) { Autonomia::Insurance::Connections::Sync.new(conexao, connector: recusando_senha).call }
      expect(described_class.periodos(account.reload).sole.last).to be_nil

      travel_to(em(2026, 11, 9)) do
        Autonomia::Insurance::Connections::Sync.new(conexao.reload, connector: Autonomia::Insurance::Connector::Mock.new).call
      end
      expect(described_class.periodos(account.reload)).to eq([[em(2026, 11, 8), em(2026, 11, 9)]])
    end

    it 'o portal aceita a senha, mas a varredura falha: o agente segue sem cotar e a espera continua' do
      varredura_falha = Class.new(Autonomia::Insurance::Connector::Mock) do
        def capabilities(**) = raise(Autonomia::Insurance::Connector::Error.new(:protocol, 'mapa ilegível'))
      end
      recusar(em(2026, 11, 8))

      travel_to(em(2026, 11, 9)) { Autonomia::Insurance::Connections::Sync.new(conexao.reload, connector: varredura_falha.new).call }

      expect(conexao.reload.ready?).to be(false)
      expect(described_class.periodos(account.reload)).to eq([[em(2026, 11, 8), nil]])
    end

    it 'a senha salva pela tela numa conexão nunca varrida: o ready sem varredura não fecha a espera' do
      recusar(em(2026, 11, 8))

      travel_to(em(2026, 11, 9)) do
        Autonomia::Insurance::Connections::Sync.new(conexao.reload, connector: Autonomia::Insurance::Connector::Mock.new,
                                                                    scan_capabilities: false).call
      end

      expect(conexao.reload.ready?).to be(true)
      expect(described_class.periodos(account.reload)).to eq([[em(2026, 11, 8), nil]])
    end

    it 'o healthcheck (sem varredura) numa conexão já varrida: o portal aceitando a senha fecha a espera' do
      recusar(em(2026, 11, 8))
      conexao.update!(last_capability_scan_at: em(2026, 11, 1))

      travel_to(em(2026, 11, 9)) do
        Autonomia::Insurance::Connections::Sync.new(conexao.reload, connector: Autonomia::Insurance::Connector::Mock.new,
                                                                    scan_capabilities: false).call
      end

      expect(described_class.periodos(account.reload)).to eq([[em(2026, 11, 8), em(2026, 11, 9)]])
    end

    it 'a senha já recusada antes do histórico e que volta direto: o período começa na queda, não some' do
      conexao.update!(status: 'auth_required', metadata: { 'last_failure' => recusa, 'fora_desde' => em(2026, 11, 1).iso8601 })

      travel_to(em(2026, 11, 20)) do
        Autonomia::Insurance::Connections::Sync.new(conexao.reload, connector: Autonomia::Insurance::Connector::Mock.new).call
      end

      expect(described_class.periodos(account.reload)).to eq([[em(2026, 11, 1), em(2026, 11, 20)]])
      expect(cobra_desde(Date.new(2026, 11, 10))).to eq(Date.new(2026, 11, 20))
    end
  end

  describe 'a cobrança da Cotação' do
    let(:admin) { create(:user, :administrator, account: account, name: 'Ana Souza') }
    # O agente nasceu em 02/11 (07:00 em São Paulo): o último dia grátis é 09/11, e a pausa começa em 10/11.
    let(:comeco) { Time.zone.local(2026, 11, 2, 10, 0, 0) }
    let(:agente) do
      Autonomia::Agents::Agent.create!(account: account, name: 'Duda', agent_type: 'insurance_quote', status: :active,
                                       enabled: true).tap do |criado|
        criado.update_columns(created_at: comeco) # rubocop:disable Rails/SkipsModelValidations
      end
    end
    let(:gratis) { Autonomia::Agents::Contratados::Gratis }

    before do
      Autonomia::PlanoDeAgente.create!(account: account, agente: chave, preco_mensal_centavos: 49_700, moeda: 'BRL',
                                       dias_gratis: 7, origem: 'oferta', gratis_desde: comeco)
    end

    # Um serviço por toque, como cada requisição da tela: o histórico da senha muda entre um toque e outro.
    def cobranca = Autonomia::PlanosDeAgente::Cobranca.new(agent: Autonomia::Agents::Agent.find(agente.id), user: admin)

    def janela(tipo) = cobranca.estado(administrador: true).dig('janelas', tipo)

    def aceitar! = cobranca.aceitar(versao: janela('aceitar')['versao'])

    def parar! = cobranca.parar(versao: janela('parar')['versao'])

    def tela = gratis.para_tela(account.reload, chave)

    # A frase que distingue a variante do texto, sem depender do formato do preço e da data no idioma do teste.
    def primeira_frase(chave)
      I18n.t("autonomia.planos_de_agente.#{chave}", nome: 'Duda', preco: '', cobra: '', fim_gratis: '').split('.').first
    end

    def aceite = Autonomia::AceiteDeAgente.where(account_id: account.id, acao: Autonomia::AceiteDeAgente::ACEITOU).sole

    it 'recusada ANTES do OK, na pausa: o aceite grava hoje, a janela e a faixa dizem que espera a conexão voltar' do
      recusar(em(2026, 11, 11))

      travel_to(em(2026, 11, 12)) do
        # A condição vem primeiro: a pessoa lê que só paga quando voltar a cotar antes do preço.
        quando, _preco, parar = janela('aceitar')['itens']
        expect(quando['texto']).to start_with(primeira_frase('aceitar.quando.sem_conexao_pausa.texto'))
        expect(parar['texto']).to eq(I18n.t('autonomia.planos_de_agente.aceitar.parar_espera.texto', nome: 'Duda'))
        aceitar!

        expect(tela).to include('situacao' => 'pagando', 'senha_recusada' => true)
        expect(tela['aceite']).to include('cobra_desde' => nil, 'espera_conexao' => true)
        expect(gratis.pausado?(agente.reload)).to be(false)
      end
      expect(aceite).to have_attributes(cobra_desde: Date.new(2026, 11, 12), de_onde: 'pausa')
      expect(aceite.texto_aviso).to include(I18n.t('autonomia.planos_de_agente.aceitar.quando.sem_conexao.titulo', nome: 'Duda'))
    end

    it 'voltou a cotar no dia X: paga de X, mês cheio, e o aceite gravado não muda' do
      recusar(em(2026, 11, 11))
      travel_to(em(2026, 11, 12)) { aceitar! }
      voltar(em(2026, 11, 20, 9))
      travel_to(em(2026, 11, 25)) do
        expect(tela['aceite']).to include('cobra_desde' => '2026-11-20', 'espera_conexao' => false)
        expect(tela).not_to have_key('senha_recusada')
        # Mês cheio a partir do dia da volta: parar no dia 25 atende até 19/12.
        expect(parar!.dig('parada', 'atende_ate')).to eq('2026-12-19')
      end
      expect(aceite.reload.cobra_desde).to eq(Date.new(2026, 11, 12))
    end

    it 'a senha recusada nos dias grátis: a janela do OK diz que só cobra quando voltar a cotar, nunca antes do dia 10' do
      recusar(em(2026, 11, 4))

      travel_to(em(2026, 11, 5)) do
        expect(janela('aceitar')['itens'].first['texto']).to start_with(primeira_frase('aceitar.quando.sem_conexao_gratis.texto'))
        aceitar!
      end
      # O registro gravado diz a mesma condição que a janela: depois dos dias grátis, só quando voltar a cotar.
      expect(aceite.texto_aviso).to include(I18n.t('autonomia.planos_de_agente.aceitar.quando.sem_conexao_gratis.titulo', nome: 'Duda'))
    end

    it 'recusada DEPOIS do OK nos dias grátis e ainda recusada no primeiro dia cobrado: espera; volta no dia X, paga de X' do
      travel_to(em(2026, 11, 5)) { aceitar! }
      recusar(em(2026, 11, 9))

      travel_to(em(2026, 11, 12)) { expect(tela['aceite']).to include('cobra_desde' => nil, 'espera_conexao' => true) }

      voltar(em(2026, 11, 15))
      travel_to(em(2026, 11, 16)) { expect(tela['aceite']).to include('cobra_desde' => '2026-11-15') }
      expect(aceite.cobra_desde).to eq(Date.new(2026, 11, 10))
    end

    it 'recusada depois que a cobrança começou: não muda a data' do
      travel_to(em(2026, 11, 5)) { aceitar! }
      recusar(em(2026, 11, 12))

      travel_to(em(2026, 11, 13)) { expect(tela['aceite']).to include('cobra_desde' => '2026-11-10', 'espera_conexao' => false) }
    end

    it 'parar enquanto espera: nada foi pago, atende até hoje, e a janela não fala em mês pago' do
      recusar(em(2026, 11, 11))
      travel_to(em(2026, 11, 12)) { aceitar! }

      travel_to(em(2026, 11, 14)) do
        texto = I18n.t('autonomia.planos_de_agente.parar.ate_espera.texto', nome: 'Duda')
        expect(janela('parar')['itens'].first['texto']).to eq(texto)
        expect(parar!.dig('parada', 'atende_ate')).to eq('2026-11-14')
      end
    end

    it 'desfez a parada com a senha recusada e parou de novo: o mês já pago continua até o fim' do
      travel_to(em(2026, 11, 5)) { aceitar! }
      travel_to(em(2026, 11, 15)) { expect(parar!.dig('parada', 'atende_ate')).to eq('2026-12-09') }
      recusar(em(2026, 11, 20))
      travel_to(em(2026, 11, 22)) { aceitar! }

      travel_to(em(2026, 11, 25)) do
        expect(janela('parar')['itens'].first['texto']).to eq(I18n.t('autonomia.planos_de_agente.parar.ate_pago.texto'))
        expect(parar!.dig('parada', 'atende_ate')).to eq('2026-12-09')
      end
    end

    describe 'a Cobrança do mês' do
      let(:novembro) { Autonomia::PlanosDeAgente::CobrancaDoMes.new(Date.new(2026, 11, 1)) }
      let(:dezembro) { Autonomia::PlanosDeAgente::CobrancaDoMes.new(Date.new(2026, 12, 1)) }
      let(:aguardando) { Autonomia::PlanosDeAgente::CobrancaDoMes::AGUARDANDO }

      before do
        recusar(em(2026, 11, 11))
        travel_to(em(2026, 11, 12)) { aceitar! }
      end

      it 'com o OK e a senha recusada: aparece aguardando, fora de "A cobrar", também no CSV' do
        linha = novembro.linhas.sole
        expect(linha).to have_attributes(situacao: aguardando, dia_da_cobranca: nil, a_cobrar_centavos: 0, cobra_desde: nil)
        expect(novembro.totais[chave]).to have_attributes(a_cobrar_centavos: 0, a_cobrar_contas: 0,
                                                          sem_cobranca: { aguardando => 1 })
        expect(novembro.csv).to include(I18n.t('super_admin.cobranca_do_mes.situacoes.aguardando_conexao'))
      end

      it 'parou esperando e o agente voltou a cotar no mesmo dia, depois: nada a cobrar' do
        travel_to(em(2026, 11, 14, 10)) { parar! }
        voltar(em(2026, 11, 14, 18))

        expect(novembro.linhas.sole).to have_attributes(dia_da_cobranca: nil, a_cobrar_centavos: 0)
      end

      it 'o OK, a parada e a volta no mesmo dia, a volta por último: nada a cobrar' do
        travel_to(em(2026, 11, 12, 13)) { parar! }
        voltar(em(2026, 11, 12, 18))

        expect(novembro.linhas.sole).to have_attributes(dia_da_cobranca: nil, a_cobrar_centavos: 0)
      end

      it 'voltou a cotar em 05/12: novembro segue aguardando, dezembro cobra no dia 5, janeiro também' do
        voltar(em(2026, 12, 5, 16))

        expect(novembro.linhas.sole).to have_attributes(situacao: aguardando, a_cobrar_centavos: 0)
        expect(dezembro.linhas.sole).to have_attributes(situacao: 'pagando', dia_da_cobranca: Date.new(2026, 12, 5),
                                                        a_cobrar_centavos: 49_700, cobra_desde: Date.new(2026, 12, 5))
        janeiro = Autonomia::PlanosDeAgente::CobrancaDoMes.new(Date.new(2027, 1, 1))
        expect(janeiro.linhas.sole).to have_attributes(dia_da_cobranca: Date.new(2027, 1, 5))
      end
    end
  end

  # Quem escreve o histórico: só este módulo, chamado só pela sincronização da conexão. Um escritor novo mudaria o dia
  # em que a Cotação começa a cobrar sem passar pela conexão: falha aqui até alguém revisar.
  it 'guarda: só a sincronização da conexão escreve o histórico da senha recusada' do
    arquivos = Dir.glob(Rails.root.join('{app,lib,enterprise}/**/*.{rb,rake,erb,jbuilder}'))
    relativo = ->(arquivo) { Pathname(arquivo).relative_path_from(Rails.root).to_s }

    chave_escrita = arquivos.select { |arquivo| File.read(arquivo).include?(described_class::KEY) }.map(&relativo)
    acompanham = arquivos.select do |arquivo|
      conteudo = File.read(arquivo)
      conteudo.include?('SenhaRecusada.acompanhar!') || conteudo.include?('SenhaRecusada.registrar_antiga!')
    end.map(&relativo)

    expect(chave_escrita).to eq(['app/services/autonomia/insurance/senha_recusada.rb'])
    expect(acompanham).to eq(['app/services/autonomia/insurance/connections/sync.rb'])
  end
end

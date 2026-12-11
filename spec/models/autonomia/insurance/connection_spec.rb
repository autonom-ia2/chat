require 'rails_helper'

RSpec.describe Autonomia::Insurance::Connection do
  let(:account) { create(:account) }

  it 'refuses to store credentials when the encryption vault is not configured' do
    allow(Chatwoot).to receive(:encryption_configured?).and_return(false)
    connection = described_class.new(account: account, username: 'a@b.com', password: 'x')

    expect(connection).not_to be_valid
    expect(connection.errors[:base].join).to include('ACTIVE_RECORD_ENCRYPTION')
  end

  it 'stores credentials, masks the login and keeps one connection per account/provider' do
    enable_test_encryption!
    connection = described_class.create!(account: account, username: 'corretora@exemplo.com.br', password: 'x')

    expect(connection.username_hint).to eq('co*******@exemplo.com.br')
    expect(connection.public_payload.keys).not_to include(:password, :username)
    expect(connection.public_payload.to_json).not_to include('corretora@exemplo.com.br')
    expect { described_class.create!(account: account, username: 'o@b.com', password: 'y') }
      .to raise_error(ActiveRecord::RecordInvalid)
  end

  # TERMO 5 DA ENTREGA 16 — o aviso de "conta em uso" não sai daqui para a tela, com nome nenhum.
  #
  # O portal manda "já existe uma sessão ativa" em TODO login (6 de 6 nos logins simultâneos de
  # 10/09/2026): é aviso de reuso da sessão compartilhada, não prova de que outra pessoa esteja na
  # conta. Publicá-lo fazia a tela de Conexões afirmar ao corretor algo que o dado não sustenta.
  # A chave pode continuar no `metadata` de uma linha antiga; o que não pode é voltar ao payload.
  #
  # A GUARDA OLHA O EFEITO, NÃO O NOME. A primeira versão deste exemplo só conferia a ausência da
  # palavra `account_already_active` — republicar o MESMO retrato com outro nome (`conta_em_uso`,
  # digamos) passava batido, e o aviso falso voltava à tela sem derrubar teste nenhum. Aqui a linha
  # COM a chave em `metadata` tem de produzir o MESMO `public_payload` da linha SEM ela: se o retrato
  # voltar a influenciar o que sai para o frontend, por qualquer caminho e com qualquer nome, os dois
  # deixam de bater.
  #
  # `updated_at` fica de fora da comparação porque gravar `metadata` é uma escrita — e é exatamente a
  # escrita que acontece entre um retrato e o outro.
  it 'publica o mesmo payload com e sem o aviso de conta em uso no metadata' do
    enable_test_encryption!
    connection = described_class.create!(account: account, username: 'a@b.com', password: 'x')
    sem_aviso = connection.public_payload

    connection.merge_metadata!('account_already_active' => { 'observed_at' => '2026-09-06T14:05:00Z',
                                                             'session_started_at' => '2026-09-06T14:02:00Z' })
    com_aviso = connection.reload.public_payload

    expect(com_aviso.except(:updated_at)).to eq(sem_aviso.except(:updated_at))
    expect(com_aviso.to_json).not_to include('account_already_active')
    expect(com_aviso.to_json).not_to include('2026-09-06T14:02:00Z')
  end

  # `forget_metadata!` NÃO PODE COBRAR UM LOCK DE LINHA DE QUEM NÃO TEM O QUE APAGAR.
  #
  # Ele roda em TODO login (`Connections::Session#open!`), e o caso comum é a chave não existir — a
  # conexão nunca passou pela versão que gravava o aviso, ou já foi limpa no primeiro login depois do
  # deploy. Sem a leitura antes do lock, cada login pagaria um `SELECT … FOR UPDATE` para descobrir
  # que não havia nada a fazer: o healthcheck varre todas as conexões de 30 em 30 minutos e o polling
  # de cotação passa por aqui de poucos em poucos segundos.
  #
  # Quando HÁ o que apagar, o lock é obrigatório: `metadata` é jsonb compartilhado (comissão da
  # corretora, diagnóstico da conexão, seguradoras pendentes) com dois escritores concorrentes de
  # verdade, e ler-alterar-gravar sem lock apaga em silêncio o que o outro acabou de registrar. Por
  # isso os dois exemplos — um trava a economia, o outro trava a segurança.
  it 'não pega lock de linha quando não existe a chave para apagar' do
    enable_test_encryption!
    connection = described_class.create!(account: account, username: 'a@b.com', password: 'x')

    expect(connection).not_to receive(:with_lock)

    connection.forget_metadata!('account_already_active')
  end

  it 'apaga sob lock de linha quando a chave existe, sem levar o resto do metadata junto' do
    enable_test_encryption!
    connection = described_class.create!(account: account, username: 'a@b.com', password: 'x')
    connection.merge_metadata!('account_already_active' => { 'observed_at' => '2026-09-06T14:05:00Z' },
                               'comissao' => { 'auto' => 12 })

    expect(connection).to receive(:with_lock).once.and_call_original

    connection.forget_metadata!('account_already_active')

    expect(connection.reload.metadata.to_h).to eq('comissao' => { 'auto' => 12 })
  end

  # Auditoria da conexão, 05/11/2026, achado 3: a varredura de uma conexão já varrida não pode tirar
  # as ferramentas da Lia. Sem varredura anterior não há capacidade nem formulário para usar.
  describe '#usable?' do
    it 'serve pronta e em varredura de conexão já varrida; não serve sem varredura anterior nem fora de ar' do
      exemplos = {
        ['ready', nil] => true,
        ['discovering', 1.day.ago] => true,
        ['discovering', nil] => false,
        ['authenticating', 1.day.ago] => false,
        ['auth_required', 1.day.ago] => false
      }

      exemplos.each do |(status, varrida_em), esperado|
        conexao = described_class.new(account: account, status: status, last_capability_scan_at: varrida_em)
        expect(conexao.usable?).to be(esperado), "#{status} varrida_em=#{varrida_em.inspect}"
      end
    end
  end

  it 'allows an empty (not_configured) record without the vault' do
    allow(Chatwoot).to receive(:encryption_configured?).and_return(false)
    expect(described_class.new(account: account)).to be_valid
  end

  describe '#record_insurers_pending_auth!' do
    let(:connection) { described_class.create!(account: account, username: 'a@b.com', password: 'x') }

    before { enable_test_encryption! }

    it 'não grava nada quando o conjunto não muda' do
      # Arrange
      connection.record_insurers_pending_auth!({ '5' => 'Allianz' }, resolvidas: [])

      # Act / Assert
      expect { connection.record_insurers_pending_auth!({ '5' => 'Allianz' }, resolvidas: ['8']) }
        .not_to(change { connection.reload.updated_at })
    end

    it 'compara com a linha de agora, não com o retrato que a cotação carregou no começo' do
      # Arrange — a cotação carregou a conexão sem pendência; outra cotação gravou a recusa depois
      retrato = described_class.find(connection.id)
      connection.record_insurers_pending_auth!({ '5' => 'Allianz' }, resolvidas: [])

      # Act
      retrato.record_insurers_pending_auth!({}, resolvidas: ['5'])

      # Assert
      expect(connection.reload.insurers_pending_auth).to be_nil
    end

    it 'lê o registro gravado antes do #3702, sem by_code, e tira só o código resolvido' do
      # Arrange
      connection.merge_metadata!('insurers_pending_auth' => { 'codes' => %w[5 9], 'names' => %w[Allianz Sancor] })

      # Act
      connection.record_insurers_pending_auth!({}, resolvidas: ['5'])

      # Assert — sem saber de quem é cada nome antigo, a tela não afirma o nome de quem já voltou a cotar
      pendentes = connection.reload.insurers_pending_auth
      expect(pendentes['codes']).to eq(['9'])
      expect(pendentes['names']).not_to include('Allianz')
    end

    it 'guarda o nome que a leitura nova traz para o registro antigo' do
      # Arrange
      connection.merge_metadata!('insurers_pending_auth' => { 'codes' => %w[9], 'names' => %w[Sancor] })

      # Act
      connection.record_insurers_pending_auth!({ '9' => 'Sancor' }, resolvidas: [])

      # Assert
      expect(connection.reload.insurers_pending_auth['by_code']).to eq('9' => 'Sancor')
    end

    it 'mantém a hora da recusa quando outra seguradora volta a cotar' do
      # Arrange
      travel_to(Time.zone.parse('2026-12-11 08:00')) do
        connection.record_insurers_pending_auth!({ '5' => 'Allianz', '9' => 'Sancor' }, resolvidas: [])
      end

      # Act
      travel_to(Time.zone.parse('2026-12-11 14:00')) { connection.record_insurers_pending_auth!({}, resolvidas: ['5']) }

      # Assert
      expect(Time.zone.parse(connection.reload.insurers_pending_auth['observed_at']))
        .to eq(Time.zone.parse('2026-12-11 08:00'))
    end

    it 'apaga o registro quando a última seguradora volta a aceitar' do
      # Arrange
      connection.record_insurers_pending_auth!({ '5' => 'Allianz' }, resolvidas: [])

      # Act
      connection.record_insurers_pending_auth!({}, resolvidas: ['5'])

      # Assert
      expect(connection.reload.insurers_pending_auth).to be_nil
    end
  end

end

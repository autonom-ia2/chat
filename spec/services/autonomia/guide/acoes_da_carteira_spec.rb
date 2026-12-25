require 'rails_helper'

# #4167: pelo Guia, corrigir um seguro e guardar a apólice nova da renovação seguem na hora, com o Desfazer. O app conectado
# pede o "sim" (`pede_toque?`) quando a apólice nova fecha como ganha a renovação aberta e algo sai sem volta: a venda
# informada à Meta ou ao Google, ou o carimbo do cartão fidelidade. É também o que o cartão da ideia do Guia avisa.
# Tudo fictício.
RSpec.describe Autonomia::Guide::Acoes do
  let(:conta) { conta_com_carteira(reporting_timezone: 'America/Sao_Paulo', locale: 'pt_BR') }
  let(:admin) { create(:user, account: conta, role: :administrator) }
  let(:marina) { create(:contact, account: conta, name: 'Marina Exemplo', phone_number: '+5511900000023') }
  let(:seguro) { criar_apolice(marina, numero: 'EX-000001', tipo: 'auto', fim_vigencia: Time.zone.today + 5) }
  let(:ajustes) { escolher_funil_de_renovacao(conta, user: admin) }
  let(:card) { por_em_renovacao(seguro, ajustes) }
  let(:guardar) { 'POST relacionamentos/seguros' }

  around { |example| with_modified_env(CRM_KANBAN_ENABLED: 'true') { example.run } }

  def guia = described_class.new(account: conta, user: admin)

  def da_nova
    { 'anteriorId' => seguro.id, 'tipo' => 'auto', 'seguradora' => 'Outra Seguradora Exemplo', 'numero' => 'OS-777001',
      'termina' => (Time.zone.today + 370).iso8601 }
  end

  def app(conta_dele = conta, quem = admin) = Mcp::Plataforma::Acoes.new(app_name: 'App', account: conta_dele, user: quem)

  def pede_toque?(corpo = da_nova) = !app.desfazivel?(guardar, { caminho: {}, corpo: corpo })

  def aviso
    guia.descrever(guardar, { caminho: {}, corpo: da_nova, descricao: 'Guardar a apólice nova.' })[:aviso]
  end

  def na_hora!(acao, corpo, **caminho)
    turno = Autonomia::Guide::Contexto.new(account: conta, user: admin)
    resultado = turno.executar(acao, { descricao: 'Pronto.', caminho: caminho, corpo: corpo })
    expect(resultado.ok).to be(true), resultado.mensagem
    turno.execucao
  end

  def desfazer!(execucao) = Autonomia::Guide::Desfazer.new(execucao: execucao.reload, user: admin).perform

  # A conversa do card veio de um anúncio: sem o clique, os jobs descartam o envio. Só a caixa oficial do WhatsApp informa
  # a Meta.
  def veio_de_um_anuncio(caixa: caixa_oficial)
    conversa = create(:conversation, account: conta, inbox: caixa, contact: marina)
    clique = { 'ctwa_clid' => 'clique-meta', 'gclid' => 'clique-google', 'touched_at' => 1.day.ago.iso8601 }
    conversa.update!(additional_attributes: { 'campaign_touches' => [clique] })
    card.update!(primary_conversation: conversa)
  end

  def caixa_oficial
    create(:channel_whatsapp, account: conta, provider: 'whatsapp_cloud', validate_provider_config: false, sync_templates: false).inbox
  end

  # O botão do site, com os sinais que a página mandou no clique.
  def veio_do_site(caixa: nil)
    oficial = caixa_oficial
    conversa = create(:conversation, account: conta, inbox: caixa || oficial, contact: marina)
    link = create(:ctwa_tracked_link, account: conta, inbox: oficial, usage: 'website', allowed_origins: ['https://exemplo.com.br'])
    create(:ctwa_tracked_link_click, account: conta, tracked_link: link, conversation: conversa, meta_signals: { 'fbp' => 'fb.1.1.1' })
    card.update!(primary_conversation: conversa)
  end

  def informar(onde, **mudou)
    config = { 'enabled' => true, 'events' => { 'won' => true, 'lost' => true } }.merge(mudou.stringify_keys)
    funil = card.pipeline
    funil.update!(metadata: funil.metadata.merge(onde => config))
  end

  def com_cartao_fidelidade
    Fidelidade::Programa.create!(account: conta, tipo: 'carimbos', a_cada_centavos: 5_000, ganha: 1, meta: 10,
                                 premio: 'Café', ligado: true, ligado_em: 1.day.ago)
  end

  it 'corrige o seguro na hora, e o Desfazer devolve o que era', :aggregate_failures do
    antes = seguro.fim_vigencia
    novo = antes + 10
    acao = 'PATCH relacionamentos/seguros/:id'

    expect(app.desfazivel?(acao, { caminho: { id: seguro.id }, corpo: { 'termina' => novo.iso8601 } })).to be(true)
    execucao = na_hora!(acao, { 'termina' => novo.iso8601 }, id: seguro.id)

    expect(seguro.reload.fim_vigencia).to eq(novo)
    expect(desfazer!(execucao)['conflitos']).to be_empty
    expect(seguro.reload.fim_vigencia).to eq(antes)
  end

  describe 'guardar a apólice nova' do
    it 'sem renovação aberta no quadro, segue na hora', :aggregate_failures do
      com_cartao_fidelidade

      expect(pede_toque?).to be(false)
      expect(aviso).to be_nil
    end

    it 'com a renovação aberta e nada que saia, segue na hora e volta inteira', :aggregate_failures do
      card
      expect(pede_toque?).to be(false)

      execucao = na_hora!(guardar, da_nova)
      expect([card.reload.status, seguro.reload.renovado_em]).to match(['won', be_present])

      expect(desfazer!(execucao)['conflitos']).to be_empty
      expect([card.reload.status, seguro.reload.renovado_em]).to eq(['open', nil])
      expect(Carteira::Apolice.where(account_id: conta.id).ids).to eq([seguro.id])
    end

    it 'sem clique de anúncio na conversa do card, nada é informado e segue na hora', :aggregate_failures do
      informar('meta_sync')
      informar('google_sync')

      expect(pede_toque?).to be(false)
      expect(aviso).to be_nil
    end

    it 'com o clique numa caixa que não informa a Meta, segue na hora', :aggregate_failures do
      veio_de_um_anuncio(caixa: create_crm_inbox(account: conta))
      informar('meta_sync')

      expect(pede_toque?).to be(false)
      expect(aviso).to be_nil
    end

    it 'o clique do site só conta quando o funil tem o Pixel', :aggregate_failures do
      veio_do_site
      informar('meta_sync')
      expect(pede_toque?).to be(false)

      informar('meta_sync', pixel_id: '2164882667623689')
      expect(pede_toque?).to be(true)
      I18n.with_locale(:pt_BR) { expect(aviso).to end_with(' A venda é informada à Meta.') }
    end

    it 'o clique do site, numa caixa sem token, só conta pela conexão de anúncios que manda àquele Pixel', :aggregate_failures do
      veio_do_site(caixa: create_crm_inbox(account: conta))
      informar('meta_sync', pixel_id: '2164882667623689')
      expect(pede_toque?).to be(false)

      conexao = instance_double(Crm::MetaAdsConnection, sends_to_pixel?: false)
      allow(Crm::MetaAdsConnection).to receive(:active_for).with(conta.id).and_return(conexao)
      expect(pede_toque?).to be(false)

      allow(conexao).to receive(:sends_to_pixel?).with('2164882667623689').and_return(true)
      expect(pede_toque?).to be(true)
    end

    it 'pede o toque quando a venda é informada à Meta, e o cartão diz de quem é a renovação', :aggregate_failures do
      veio_de_um_anuncio
      informar('meta_sync')

      expect(pede_toque?).to be(true)
      I18n.with_locale(:pt_BR) do
        expect(aviso).to eq('Isto também marca a renovação de Marina Exemplo como ganha. A venda é informada à Meta.')
      end
      I18n.with_locale(:en) { expect(aviso).to eq("This also marks Marina Exemplo's renewal as won. The sale is reported to Meta.") }
    end

    it 'fala como a conta fala: a corretora lê "fechada"' do
      veio_de_um_anuncio
      informar('meta_sync')

      with_modified_env(AUTONOMIA_PACOTES_ENABLED: 'true') do
        I18n.with_locale(:pt_BR) { expect(aviso).to start_with('Isto também marca a renovação de Marina Exemplo como fechada. ') }
      end
    end

    it 'pede o toque quando a venda é informada ao Google, e diz os dois quando são os dois', :aggregate_failures do
      veio_de_um_anuncio
      informar('google_sync')

      expect(pede_toque?).to be(true)
      I18n.with_locale(:pt_BR) { expect(aviso).to end_with(' A venda é informada ao Google.') }
      informar('meta_sync')
      I18n.with_locale(:pt_BR) { expect(aviso).to end_with(' A venda é informada à Meta e ao Google.') }
    end

    it 'o envio desligado, ou que não informa a venda, não pede toque', :aggregate_failures do
      veio_de_um_anuncio
      informar('meta_sync', enabled: false)
      informar('google_sync', events: { 'won' => false, 'lost' => true })

      expect(pede_toque?).to be(false)
    end

    it 'no funil que não conta como venda, nada sai', :aggregate_failures do
      com_cartao_fidelidade
      card.update!(value_cents: 12_000)
      card.pipeline.update!(counts_as_sale: false)

      expect(pede_toque?).to be(false)
    end

    it 'só com o cartão fidelidade, pede o toque quando a compra dá carimbo', :aggregate_failures do
      programa = com_cartao_fidelidade
      card
      expect(pede_toque?).to be(false)

      card.update!(value_cents: 12_000)
      expect(pede_toque?).to be(true)
      I18n.with_locale(:pt_BR) do
        expect(aviso).to eq('Isto também marca a renovação de Marina Exemplo como ganha. A compra também conta no cartão fidelidade.')
      end
      I18n.with_locale(:en) { expect(aviso).to end_with(' The purchase also counts on the loyalty card.') }

      programa.update!(ligado: false)
      expect(pede_toque?).to be(false)
    end

    it 'o card sem pessoa não dá carimbo, e segue na hora', :aggregate_failures do
      com_cartao_fidelidade
      card.update!(value_cents: 12_000, contact: nil)

      expect(pede_toque?).to be(false)
      expect(aviso).to be_nil
    end

    it 'seguro anterior de outra conta não conta, nem mostra de quem é', :aggregate_failures do
      veio_de_um_anuncio
      informar('meta_sync')
      outra = conta_com_carteira
      quem = create(:user, account: outra, role: :administrator)
      pedido = { caminho: {}, corpo: da_nova, descricao: 'Guardar.' }

      expect(app(outra, quem).desfazivel?(guardar, pedido)).to be(true)
      expect(described_class.new(account: outra, user: quem).descrever(guardar, pedido)[:aviso]).to be_nil
    end

    it 'seguro que já renovou, ou renovação já fechada, segue na hora', :aggregate_failures do
      veio_de_um_anuncio
      informar('meta_sync')
      Carteira::Renovacao::Fechar.new(seguro, user: admin).renovou

      expect(pede_toque?).to be(false)
      expect(pede_toque?(da_nova.merge('anteriorId' => 'x'))).to be(false)
    end
  end
end

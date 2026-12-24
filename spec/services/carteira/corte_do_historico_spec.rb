require 'rails_helper'

# #4147: a ficha passou para outro WhatsApp, e a conversa é a mesma. O que ficou de antes não vai à IA, só quando o agente já tinha mostrado
# seguro. Os dados são fictícios.
RSpec.describe Carteira::CorteDoHistorico, :aggregate_failures do
  let(:consulta) { Autonomia::Agents::Tools::Native::SegurosDoCliente }
  let(:account) { com_a_carteira!(conta_da_fase2).tap { |conta| conta.enable_features!(consulta::FLAG) } }
  let(:agent) { ligar_o_seguro_no!(criar_principal(account)) }
  let(:inbox) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 'corretora' }).inbox }
  let(:contato) do
    create(:contact, account: account, phone_number: '+5511987654321', custom_attributes: { 'waha_whatsapp_chat_id' => '5511987654321@c.us' })
  end
  let(:conversa) { conversa_na(inbox) }
  let(:confirmacao) { Carteira::Confirmacao.find_by(contact_inbox_id: conversa.contact_inbox_id) }
  let!(:apolice) do
    create(:carteira_apolice, account: account, contact: contato, dono_documento: '10020030088', numero: 'EX-000111', numero_chave: 'EX000111')
  end

  def conversa_na(caixa, **vinculo)
    create(:conversation, account: account, inbox: caixa, contact: contato, assignee: nil,
                          contact_inbox: create(:contact_inbox, contact: contato, inbox: caixa, **vinculo))
  end

  def consultar(numa = conversa)
    entrega = Autonomia::Agents::Tools::Delivery.new(conversation: numa.reload, agent_inbox: nil, origin_message_id: 1)
    JSON.parse(consulta.new(agent: agent, params: {}, delivery: entrega).call)['situacao']
  end

  def outro_whatsapp!(numero = '5511900000099')
    travel 1.minute
    contato.reload.update!(custom_attributes: { 'waha_whatsapp_chat_id' => "#{numero}@c.us" })
    travel 1.minute
  end

  def disse(texto, numa = conversa)
    create(:message, account: account, inbox: numa.inbox, conversation: numa, message_type: :incoming, content: texto)
  end

  def ligou(combinado, numa = conversa)
    create(:call, account: account, inbox: numa.inbox, conversation: numa, contact: contato, provider: :waha, provider_call_id: SecureRandom.hex(6),
                  status: 'completed', started_at: Time.current, duration_seconds: 120,
                  meta: { 'agente_ia' => agent.id, Autonomia::Agents::Voz::Ferramentas::COMBINADO => combinado })
  end

  def lidas = described_class.nesta(conversa.messages, conversa.reload).pluck(:content)

  describe 'quando corta' do
    it 'com o seguro mostrado antes da troca, a partir dela; a equipe continua com a conversa inteira' do
      disse('de antes')
      expect(consultar).to eq('seguros')
      expect(described_class.desde(conversa)).to be_nil

      outro_whatsapp!
      disse('de agora')
      expect(lidas).to eq(['de agora'])
      expect(conversa.messages.pluck(:content)).to include('de antes', 'de agora')
    end

    it 'sem o seguro mostrado, ou com ele mostrado só depois da troca, nada é esquecido' do
      disse('de antes')
      outro_whatsapp!
      expect(lidas).to include('de antes')

      Carteira::Confirmacao.mostrou?(conversa.contact_inbox, account)
      expect(lidas).to include('de antes')
    end

    it 'com duas trocas, vale a mais recente' do
      consultar
      outro_whatsapp!
      disse('do segundo')
      outro_whatsapp!('5511900000088')
      disse('do terceiro')

      expect(lidas).to eq(['do terceiro'])
    end

    it 'a volta ao número de antes também é troca, com o código dele ainda guardado na ficha' do
      contato.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '5511987654321@c.us', 'waha_whatsapp_lid' => '123@lid' })
      consultar
      travel 1.minute
      Waha::ContactChatId.store!(contato.reload, '5511900000099@c.us')
      travel 1.minute
      disse('do segundo')
      travel 1.minute
      Waha::ContactChatId.store!(contato.reload, '123@lid')
      disse('do primeiro')

      expect(contato.reload.custom_attributes).to include('waha_whatsapp_jid' => '5511900000099@c.us')
      expect(lidas).to eq(['do primeiro'])

      travel 1.minute
      Waha::ContactChatId.store!(contato, '5511900000099@c.us')
      expect(lidas).to be_empty
    end

    it 'a volta ao WhatsApp da ficha que foi juntada também' do
      consultar
      fica = create(:contact, account: account, custom_attributes: { 'waha_whatsapp_chat_id' => '700@lid' })
      travel 1.minute
      ContactMergeAction.new(account: account, base_contact: fica, mergee_contact: contato.reload).perform
      Waha::ContactChatId.store!(fica.reload, '700@lid')
      travel 1.minute
      disse('de quem ficou')
      expect(lidas).to eq(['de quem ficou'])

      travel 1.minute
      Waha::ContactChatId.store!(fica.reload, '5511987654321@c.us')
      expect(lidas).to be_empty
    end

    it 'o código de outra pessoa, com o número da primeira ainda guardado: a volta dela também corta' do
      contato.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '5511987654321@c.us', 'waha_whatsapp_jid' => '5511987654321@c.us' })
      Waha::ContactChatId.store!(contato, '900@lid')
      travel 1.minute
      allow(Waha::Ligacoes::LinhaDoHibrido).to receive(:telefone).with(inbox, '900@lid').and_return('5511900000099')
      create(:carteira_apolice, account: account, dono_documento: '40050060007', numero: 'EX-000222', numero_chave: 'EX000222')
      Carteira::Confirmacao.create!(account: account, contact_inbox: conversa.contact_inbox, documento: '40050060007', numero: '5511900000099',
                                    confirmada_em: Time.current, usada_em: Time.current)
      expect(consultar).to eq('seguros')
      disse('do segundo')
      travel 1.minute
      Waha::ContactChatId.store!(contato.reload, '5511987654321@c.us')

      expect(lidas).to be_empty
    end

    it 'a ficha que passa a outra pessoa enquanto o WhatsApp diz de quem é o código continua lembrando o número da primeira' do
      Waha::ContactChatId.store!(contato, '5511987654321@c.us')
      conversa
      travel 1.minute
      Waha::ContactChatId.store!(contato, '123@lid')
      allow(Waha::Ligacoes::LinhaDoHibrido).to receive(:telefone).with(inbox, '123@lid') do
        travel 1.minute
        Waha::ContactChatId.store!(Contact.find(contato.id), '900@lid')
        '5511987654321'
      end
      consultar

      expect(contato.reload.additional_attributes[Carteira::NumeroDaConversa::DE_ANTES]).to include('5511987654321@c.us')
    end

    it 'o telefone corrigido, com o mesmo WhatsApp de volta, é uma troca só' do
      enderecos = { 'waha_whatsapp_chat_id' => '5511987654321@c.us', 'waha_whatsapp_lid' => '123@lid' }
      contato.update!(custom_attributes: enderecos)
      consultar
      travel 1.minute
      contato.reload.update!(custom_attributes: {})
      travel 1.minute
      disse('depois de corrigir')
      travel 1.minute
      contato.reload.update!(custom_attributes: enderecos)

      expect(lidas).to eq(['depois de corrigir'])
    end

    it 'o mesmo WhatsApp que vai do número para o código dele, e volta, não corta' do
      contato.update!(custom_attributes: { 'waha_whatsapp_chat_id' => '5511987654321@c.us', 'waha_whatsapp_jid' => '5511987654321@c.us',
                                           'waha_whatsapp_lid' => '123@lid' })
      disse('de sempre')
      consultar
      travel 1.minute
      ['123@lid', '5511987654321@c.us'].each { |endereco| Waha::ContactChatId.store!(contato.reload, endereco) }

      expect(lidas).to eq(['de sempre'])
    end

    it 'o número que passa a mandar pelo código corta uma vez; consultado pelo código, é a mesma pessoa, e não corta mais' do
      Waha::ContactChatId.store!(contato, '5511987654321@c.us')
      consultar
      travel 1.minute
      Waha::ContactChatId.store!(contato.reload, '123@lid')
      allow(Waha::Ligacoes::LinhaDoHibrido).to receive(:telefone).with(inbox, '123@lid').and_return('5511987654321')
      leu_antes = Contact.find(contato.id)
      expect(consultar).to eq('seguros')
      leu_antes.update!(additional_attributes: leu_antes.additional_attributes.merge('city' => 'Recife'))
      disse('pelo código')
      travel 1.minute
      ['5511987654321@c.us', '123@lid'].each { |endereco| Waha::ContactChatId.store!(contato.reload, endereco) }

      expect(lidas).to eq(['pelo código'])
    end

    it 'no WhatsApp oficial, em que o número é o do vínculo, a conversa não é cortada' do
      oficial = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
      no_oficial = conversa_na(oficial, source_id: '5511987654321')
      expect(consultar(no_oficial)).to eq('seguros')
      outro_whatsapp!

      expect(described_class.desde(no_oficial.reload)).to be_nil
    end
  end

  # A resposta vai para o e-mail da ficha.
  describe 'no e-mail' do
    let(:por_email) { conversa_na(create(:channel_email, account: account).inbox) }

    before do
      contato.update!(email: 'ana@exemplo.com')
      disse('de antes', por_email)
      Carteira::Confirmacao.mostrou?(por_email.contact_inbox, account)
      travel 1.minute
    end

    def lidas_no_email = described_class.nesta(por_email.messages, por_email.reload).pluck(:content)

    it 'a troca do endereço corta, e a de maiúsculas, a do nome e a do WhatsApp não' do
      contato.reload.update!(email: 'Ana@Exemplo.com', name: 'Ana Souza')
      outro_whatsapp!
      expect(lidas_no_email).to eq(['de antes'])

      contato.reload.update!(email: 'outra@exemplo.com')
      travel 1.minute
      disse('de agora', por_email)
      expect(lidas_no_email).to eq(['de agora'])
    end

    it 'a do endereço não corta a conversa do WhatsApp' do
      Carteira::Confirmacao.mostrou?(conversa.contact_inbox, account)
      travel 1.minute
      contato.reload.update!(email: 'outra@exemplo.com')

      expect(described_class.desde(conversa.reload)).to be_nil
    end

    it 'a ficha juntada a outra, com outro e-mail, também corta' do
      outra = create(:contact, account: account, email: 'outra@exemplo.com')
      ContactMergeAction.new(account: account, base_contact: outra, mergee_contact: contato.reload).perform

      expect(lidas_no_email).to be_empty
    end

    it 'a ficha sem e-mail que recebe a dele na junção não corta: o endereço é o mesmo' do
      so_o_whatsapp = create(:contact, account: account, email: nil)
      ContactMergeAction.new(account: account, base_contact: so_o_whatsapp, mergee_contact: contato.reload).perform

      expect(so_o_whatsapp.reload.email).to eq('ana@exemplo.com')
      expect(lidas_no_email).to eq(['de antes'])
    end

    it 'quem responde pelo e-mail novo não lê a ligação do WhatsApp em que o seguro foi mostrado a quem estava antes' do
      ligou('mandar a apólice de março')
      Carteira::Confirmacao.mostrou?(conversa.contact_inbox, account)
      ultima = -> { Autonomia::Agents::Operate::MemoriaDoTurno.ultima_ligacao_de_outra_conversa(por_email.reload) }
      expect(ultima.call).to be_present

      travel 1.minute
      contato.reload.update!(email: 'outra@exemplo.com')
      expect(ultima.call).to be_nil
    end

    it 'o primeiro e-mail da ficha, posto depois de o seguro ser mostrado no WhatsApp: quem responde por ele não lê a ligação de lá' do
      contato.reload.update_columns(email: nil) # rubocop:disable Rails/SkipsModelValidations
      ligou('mandar a apólice de março')
      Carteira::Confirmacao.mostrou?(conversa.contact_inbox, account)
      travel 1.minute
      contato.reload.update!(email: 'outra@exemplo.com')

      expect(Autonomia::Agents::Operate::MemoriaDoTurno.ultima_ligacao_de_outra_conversa(por_email.reload)).to be_nil
      expect(described_class.desde(conversa.reload)).to be_nil
    end

    it 'o card de antes do primeiro e-mail segue com o lembrete automático, e o de antes da troca do e-mail vai para a equipe' do
      contato.reload.update_columns(email: nil) # rubocop:disable Rails/SkipsModelValidations
      Carteira::Confirmacao.mostrou?(conversa.contact_inbox, account)
      card = instance_double(Crm::Card, created_at: Time.current)
      travel 1.minute
      contato.reload.update!(email: 'ana@exemplo.com')
      expect(described_class.de_antes?(card, por_email.reload)).to be(false)

      contato.reload.update!(email: 'outra@exemplo.com')
      expect(described_class.de_antes?(card, por_email.reload)).to be(true)
    end

    it 'quem tinha lido a ficha antes da troca não apaga a marca ao gravar' do
      antiga = Contact.find(contato.id)
      contato.reload.update!(email: 'outra@exemplo.com')
      antiga.update!(additional_attributes: { 'city' => 'Santos' })

      expect(described_class.desde(por_email.reload)).to be_present
    end
  end

  describe 'a data da consulta' do
    it 'é a da primeira, e a linha que só tem ela não é confirmação nem conta erro' do
      consultar
      primeira = confirmacao.consultada_em
      travel 1.hour
      consultar

      expect(confirmacao.reload).to have_attributes(consultada_em: primeira, documento: nil, confirmada_em: nil, usada_em: nil, erros: 0)
      cliente = Carteira::ClienteDoNumero.da_conversa(conversa.reload)
      expect(cliente.documento).to be_nil
      expect(cliente).not_to be_bloqueado
    end

    it 'sem seguro para mostrar, não é gravada' do
      apolice.update!(contact: create(:contact, account: account))
      expect(consultar).to eq('precisa_confirmar')
      expect(Carteira::Confirmacao.where.not(consultada_em: nil)).to be_empty
    end

    it 'se não deu para gravar, o seguro não sai, e o agente passa para a equipe, sem pedir documento' do
      allow(Carteira::Confirmacao).to receive(:create_or_find_by!).and_raise(ActiveRecord::StatementInvalid)
      entrega = Autonomia::Agents::Tools::Delivery.new(conversation: conversa.reload, agent_inbox: nil, origin_message_id: 1)
      resposta = JSON.parse(consulta.new(agent: agent, params: {}, delivery: entrega).call)

      expect(resposta).to include('situacao' => 'a_conferir', 'orientacao' => consulta::ORIENTACOES[:a_conferir])
      expect(resposta).not_to have_key('seguros')
    end
  end

  describe 'por onde a IA lê' do
    let(:outra) { conversa_na(create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 'filial' }).inbox) }

    before do
      disse('vale até março')
      ligou('mandar a apólice de março')
      disse('nesta caixa sem consulta', outra)
      consultar
      outro_whatsapp!
    end

    it 'na conversa: as mensagens, as ligações e o combinado que a ligação retoma' do
      disse('bom dia')

      escritas = Autonomia::Agents::LinhaDoTempo::Escritas.linhas(conversa.reload, agent).join
      expect(escritas).to include('bom dia')
      expect(escritas).not_to include('março')
      expect(Autonomia::Agents::LinhaDoTempo.ligacoes(conversa, agent)).to be_empty
      expect(Autonomia::Agents::Voz::Retomada.bloco(agent: agent, conversation: conversa)).to be_nil

      ligou('ligar na sexta')
      expect(Autonomia::Agents::Voz::Retomada.bloco(agent: agent, conversation: conversa)).to include('ligar na sexta')
    end

    it 'de outra conversa da mesma ficha: a última ligação e a busca no histórico' do
      disse('depois da troca')
      leitor = instance_double(Autonomia::Agents::HistoricoDoCliente::Leitor)
      itens = []
      allow(Autonomia::Agents::HistoricoDoCliente::Leitor).to receive(:new).and_return(leitor)
      allow(leitor).to receive(:achar) { |_pergunta, lidos| itens.replace(lidos.map(&:texto)) && [] }

      Autonomia::Agents::HistoricoDoCliente.new(conversation: outra.reload, agent: agent).buscar('até quando vale')
      expect(itens.join).to include('nesta caixa sem consulta', 'depois da troca')
      expect(itens.join).not_to include('março')
      expect(Autonomia::Agents::Operate::MemoriaDoTurno.ultima_ligacao_de_outra_conversa(outra)).to be_nil
    end
  end
end

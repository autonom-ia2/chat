require 'rails_helper'

# #4147 — no Instagram, no Messenger, no site e no e-mail não há número: a pessoa diz o CPF e mais um dado na própria conversa. Os dados são
# fictícios.
RSpec.describe Carteira::PessoaDoCanal, :aggregate_failures do
  let(:consulta) { Autonomia::Agents::Tools::Native::SegurosDoCliente }
  let(:account) { com_a_carteira!(conta_da_fase2).tap { |conta| conta.enable_features!(consulta::FLAG) } }
  let(:agent) { ligar_o_seguro_no!(criar_principal(account)) }
  let(:contato) { create(:contact, account: account, email: 'ana@exemplo.com', phone_number: '+5511900000031') }
  let(:cpf) { '10020030088' }
  let(:certo) { { cpf: cpf, placa: 'ABC1D23' } }

  before do
    create(:carteira_apolice, account: account, contact: contato, dono_documento: cpf, numero: 'EX-000111', numero_chave: 'EX000111',
                              placa: 'ABC1D23')
  end

  def no_site(contato = create(:contact, account: account))
    conversa(create(:channel_widget, account: account).inbox, contato)
  end

  def conversa(inbox, contato, vinculo = create(:contact_inbox, contact: contato, inbox: inbox))
    create(:conversation, account: account, inbox: inbox, contact: contato, contact_inbox: vinculo)
  end

  def disse(conversa, texto, **atributos)
    create(:message, account: account, inbox: conversa.inbox, conversation: conversa, message_type: :incoming, content: texto, **atributos)
  end

  def situacao(conversa, ligacao: nil, **params)
    delivery = Autonomia::Agents::Tools::Delivery.new(conversation: conversa.reload, agent_inbox: nil, origin_message_id: 1)
    delivery.na_ligacao!(ligacao, ouvido: Autonomia::Agents::Voz::OuvidoNaLigacao.new(ligacao)) if ligacao
    JSON.parse(consulta.new(agent: agent, params: params.stringify_keys, delivery: delivery).call)['situacao']
  end

  it 'em cada canal, confirma na conversa e responde; a ficha, sozinha, não basta' do
    caixas = [create(:channel_instagram, account: account).inbox, create(:channel_widget, account: account).inbox]
    caixas.each do |inbox|
      nela = conversa(inbox, contato)
      expect(consulta.no_turno?(nela)).to be(true)
      expect(situacao(nela)).to eq('precisa_confirmar')
      expect(situacao(nela, **certo)).to eq('cpf_nao_escrito')

      disse(nela, "Meu CPF é #{cpf}, placa ABC1D23")
      expect(situacao(nela, **certo)).to eq('seguros')
      expect(situacao(nela)).to eq('seguros')
    end
  end

  it 'pedida a apólice, o agente diz que ela vai para o WhatsApp dele; sem WhatsApp, que a equipe manda' do
    apolice = Carteira::Apolice.sole
    guardar_pdf_na(apolice)
    apolice.update!(coberturas: { 'linhas' => [{ 'nome' => 'Vidros', 'contratada' => true }], 'pagamento' => {}, 'so_dele' => true },
                    coberturas_do_pdf: apolice.pdf.blob_id)
    nela = no_site
    pedido = disse(nela, "Meu CPF é #{cpf}, placa ABC1D23")
    pdf = lambda do |mandar = 'mandar', mensagem = pedido|
      delivery = Autonomia::Agents::Tools::Delivery.new(conversation: nela.reload, agent_inbox: nil, origin_message_id: mensagem.id)
      resposta = JSON.parse(consulta.new(agent: agent, params: certo.stringify_keys.merge('pdf' => mandar), delivery: delivery).call)
      [resposta['pdf'], delivery.cartoes.size]
    end
    expect(pdf.call).to eq([Carteira::SegurosParaOAgente::PDF_COM_A_EQUIPE, 0])

    canal = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    no_whatsapp = conversa(canal.inbox, contato, create(:contact_inbox, contact: contato, inbox: canal.inbox, source_id: '5511900000031'))
    disse(no_whatsapp, 'Oi')
    expect(pdf.call).to match([include('vai agora ao WhatsApp do cadastro dele'), 1])

    create(:message, account: account, inbox: canal.inbox, conversation: no_whatsapp, message_type: :outgoing,
                     sender: create(:agent_bot, account: account),
                     content_attributes: { consulta::EntregaDaApolice::CHAVE_DO_BLOB => apolice.pdf.blob_id })
    expect(pdf.call).to eq([consulta::PDF_JA_FOI_NO_WHATSAPP, 0])
    expect(pdf.call('mandar_de_novo')).to eq([consulta::PDF_ACABOU_DE_IR_NO_WHATSAPP, 0])
    nao_chegou = disse(nela, 'não chegou', created_at: 1.minute.from_now)
    expect(pdf.call('mandar_de_novo', nao_chegou)).to match([include('vai agora'), 1])
  end

  it 'no canal de API, na ficha com duas contas na mesma caixa e na ligação, a equipe responde' do
    expect(consulta.no_turno?(conversa(create(:channel_api, account: account).inbox, contato))).to be(false)

    no_instagram = conversa(create(:channel_instagram, account: account).inbox, contato)
    expect(Carteira::NumeroDaConversa.da(no_instagram, ligacao: instance_double(Call))).to be_nil
    create(:contact_inbox, contact: contato, inbox: no_instagram.inbox)
    expect(consulta.no_turno?(no_instagram)).to be(false)
  end

  # Operate::DestinoDoSeguro: o que acontece com a resposta está em chunked_delivery_job_destino_do_seguro_spec.
  describe 'o destino, entre a consulta e o envio' do
    def mudou?(conversa)
      delivery = Autonomia::Agents::Tools::Delivery.new(conversation: conversa.reload, agent_inbox: nil, origin_message_id: 1)
      consulta.new(agent: agent, params: {}, delivery: delivery).call
      yield
      Autonomia::Agents::Operate::DestinoDoSeguro.mudou?(conversa.reload, delivery.destino_do_seguro)
    end

    it 'muda quando a ficha ganha outro e-mail, e não quando só o nome muda' do
      por_email = conversa(create(:channel_email, account: account).inbox, contato)
      expect(mudou?(por_email) { contato.update!(name: 'Ana Souza') }).to be(false)
      expect(mudou?(por_email) { contato.update!(email: 'outra@exemplo.com') }).to be(true)
    end

    it 'muda quando a ficha é juntada a outra que já fala por esta caixa' do
      inbox = create(:channel_instagram, account: account).inbox
      no_instagram = conversa(inbox, contato)
      outra = create(:contact, account: account)
      create(:contact_inbox, contact: outra, inbox: inbox)

      expect(mudou?(no_instagram) { ContactMergeAction.new(account: account, base_contact: outra, mergee_contact: contato).perform }).to be(true)
    end

    it 'no site não muda: a resposta fica na conversa' do
      expect(mudou?(no_site(contato)) { contato.update!(email: 'outra@exemplo.com') }).to be(false)
    end
  end

  describe 'no site' do
    let(:vinculo) { create(:contact_inbox, contact: contato, inbox: create(:channel_widget, account: account).inbox) }
    let(:primeira) { conversa(vinculo.inbox, contato, vinculo) }

    before do
      disse(primeira, "Meu CPF é #{cpf}")
      situacao(primeira, **certo)
    end

    it 'vale só naquela conversa, mesmo no mesmo navegador' do
      expect(situacao(primeira)).to eq('seguros')
      outra = conversa(vinculo.inbox, contato, vinculo)
      expect(situacao(outra)).to eq('precisa_confirmar')
      expect(situacao(outra, placa: 'ABC1D23')).to eq('falta_cpf')
    end

    it 'vale por um dia' do
      travel(23.hours) { expect(situacao(primeira)).to eq('seguros') }
      travel(25.hours) do
        expect(situacao(primeira)).to eq('precisa_confirmar')
        expect(situacao(primeira, **certo)).to eq('cpf_nao_escrito')
      end
    end
  end

  describe 'a cópia da conversa do site por e-mail' do
    # Fora de spec/mailers, o e-mail do teste sairia pelo sendmail (config/initializers/mailer.rb).
    around do |exemplo|
      antes = ActionMailer::Base.delivery_method
      ActionMailer::Base.delivery_method = :test
      exemplo.run
    ensure
      ActionMailer::Base.delivery_method = antes
      ActionMailer::Base.deliveries.clear
    end

    def confirmou!(conversa)
      disse(conversa, "Meu CPF é #{cpf}")
      expect(situacao(conversa, **certo)).to eq('seguros')
    end

    def copia_de(conversa)
      confirmou!(conversa)
      resposta = create(:message, account: account, inbox: conversa.inbox, conversation: conversa, message_type: :outgoing, content: 'Até 10/12.')
      with_modified_env(SMTP_ADDRESS: 'smtp.exemplo.com') { ConversationReplyMailer.reply_with_summary(conversa, resposta.id).deliver_now }
    end

    it 'não vai para o e-mail de uma ficha que não é a do segurado' do
      expect(copia_de(no_site(create(:contact, account: account, email: 'outro@exemplo.com')))).to be_nil
    end

    it 'vai para o do segurado, e não quando a ficha tem também o seguro de outra pessoa' do
      expect(copia_de(no_site(contato)).to).to eq(['ana@exemplo.com'])

      create(:carteira_apolice, account: account, contact: contato, dono_documento: '10020030169', numero: 'EX-000222', numero_chave: 'EX000222')
      expect(copia_de(no_site(contato))).to be_nil
    end

    it 'não vai para o e-mail que entrou na ficha depois de o seguro ser mostrado; a conversa nova que ele confirmar, sim' do
      dele = no_site(contato)
      copia_de(dele)
      travel(1.minute) { contato.reload.update!(email: 'novo@exemplo.com') }

      travel(2.minutes) do
        expect(Carteira::CopiaPorEmail.pode?(dele.reload)).to be(false)
        expect(copia_de(conversa(dele.inbox, contato, dele.contact_inbox)).to).to eq(['novo@exemplo.com'])
      end
    end

    it 'nem para o primeiro e-mail da ficha, se ele entrou depois' do
      contato.update!(email: nil)
      dele = no_site(contato)
      confirmou!(dele)
      travel(1.minute) { contato.reload.update!(email: 'novo@exemplo.com') }

      expect(Carteira::CopiaPorEmail.pode?(dele.reload)).to be(false)
    end

    it 'sai como sempre quando ninguém confirmou nada, e na conversa que a pessoa abre depois de confirmar em outra' do
      primeira = no_site(create(:contact, account: account, email: 'outro@exemplo.com'))
      expect(Carteira::CopiaPorEmail.pode?(primeira)).to be(true)
      copia_de(primeira)

      travel(3.days) do
        depois = conversa(primeira.inbox, primeira.contact, primeira.contact_inbox)
        expect(Carteira::CopiaPorEmail.pode?(depois)).to be(true)
        expect(Carteira::CopiaPorEmail.pode?(primeira)).to be(false)
      end
    end

    it 'a conversa de quem usou o navegador antes não vai para o segurado que confirmou depois' do
      create(:carteira_apolice, account: account, dono_documento: '10020030169', numero: 'EX-000222', numero_chave: 'EX000222', placa: 'ABC1D24')
      emprestada = no_site(contato)
      disse(emprestada, 'Meu CPF é 10020030169')
      expect(situacao(emprestada, cpf: '10020030169', placa: 'ABC1D24')).to eq('seguros')

      travel(1.minute) { expect(copia_de(conversa(emprestada.inbox, contato, emprestada.contact_inbox)).to).to eq(['ana@exemplo.com']) }
      expect(Carteira::CopiaPorEmail.pode?(emprestada)).to be(false)
    end

    it 'com duas pessoas na mesma conversa, a cópia não leva o seguro de uma para o e-mail da outra' do
      create(:carteira_apolice, account: account, dono_documento: '10020030169', numero: 'EX-000222', numero_chave: 'EX000222', placa: 'ABC1D24')
      nela = no_site(contato)
      disse(nela, 'Meu CPF é 10020030169')
      expect(situacao(nela, cpf: '10020030169', placa: 'ABC1D24')).to eq('seguros')

      travel(1.minute) { confirmou!(nela) }
      expect(Carteira::CopiaPorEmail.pode?(nela)).to be(false)
      travel(2.minutes) { expect(Carteira::CopiaPorEmail.pode?(conversa(nela.inbox, contato, nela.contact_inbox))).to be(true) }
    end

    it 'a conversa pedida pelo site não sai se o seguro entrou nela antes do envio' do
      [create(:contact, account: account, email: 'outro@exemplo.com'), contato].each do |ficha|
        nela = no_site(ficha)
        pedida = ConversationReplyMailer.with(account: account, para_a_ficha: true).conversation_transcript(nela, ficha.email)
        confirmou!(nela)
        with_modified_env(SMTP_ADDRESS: 'smtp.exemplo.com') { pedida.deliver_now }
      end

      expect(ActionMailer::Base.deliveries.map(&:to)).to eq([['ana@exemplo.com']])
    end

    it 'a conversa pedida pelo site não vai para o e-mail que saiu da ficha antes do envio' do
      contato.update!(email: 'antigo@exemplo.com')
      nela = no_site(contato)
      pedida = ConversationReplyMailer.with(account: account, para_a_ficha: true).conversation_transcript(nela, 'antigo@exemplo.com')
      contato.update!(email: 'ana@exemplo.com')
      travel(1.minute) { confirmou!(nela) }
      with_modified_env(SMTP_ADDRESS: 'smtp.exemplo.com') { pedida.deliver_now }

      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it 'a automação que manda a conversa por e-mail pula o da ficha e mantém o da equipe' do
      nela = no_site(create(:contact, account: account, email: 'outro@exemplo.com'))
      copia_de(nela)
      ActionMailer::Base.deliveries.clear

      with_modified_env(SMTP_ADDRESS: 'smtp.exemplo.com') do
        perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
          ActionService.new(nela).send_email_transcript(['{{contact.email}}, equipe@exemplo.com'])
        end
      end
      expect(ActionMailer::Base.deliveries.map(&:to)).to eq([['equipe@exemplo.com']])
    end
  end

  describe 'no e-mail' do
    let(:thread) { conversa(create(:channel_email, account: account).inbox, contato) }

    def de(endereco) = { content_attributes: { email: { from: [endereco] } } }

    it 'só conta o que veio do endereço para onde a resposta vai' do
      disse(thread, "O CPF dela é #{cpf}", **de('outro@exemplo.com'))
      expect(situacao(thread, **certo)).to eq('cpf_nao_escrito')

      disse(thread, "Meu CPF é #{cpf}", **de('Ana@exemplo.com'))
      expect(situacao(thread, **certo)).to eq('seguros')
    end

    it 'trocado o e-mail da ficha, o novo confirma de novo' do
      disse(thread, "Meu CPF é #{cpf}", **de('ana@exemplo.com'))
      expect(situacao(thread, **certo)).to eq('seguros')

      contato.update!(email: 'novo@exemplo.com')
      expect(situacao(thread)).to eq('precisa_confirmar')
      expect(situacao(thread, **certo)).to eq('cpf_nao_escrito')
    end
  end

  describe 'os dados que não batem' do
    it 'contam por CPF, somando as conversas, e não dizem se ele tem seguro' do
      5.times do
        tentativa = no_site
        disse(tentativa, "Meu CPF é #{cpf}")
        expect(situacao(tentativa, cpf: cpf, placa: 'XYZ9A87')).to eq('nao_bateu')
      end

      outra = no_site
      disse(outra, "Meu CPF é #{cpf}")
      expect(situacao(outra, placa: 'ABC1D23')).to eq('nao_bateu')
      expect(situacao(outra, **certo)).to eq('nao_bateu')
    end

    it 'valem por uma hora desde o último, e tentar durante a espera não a estica' do
      erros = Carteira::ErrosDoCpf.new(account, conta: true)
      chave = erros.send(:chave, cpf)
      expect(erros.tentar?(cpf)).to be(true)
      3.times { expect(erros.tentar?(cpf)).to be(true) }
      Redis::Alfred.expire(chave, 60)
      expect(erros.tentar?(cpf)).to be(true)
      expect(Redis::Alfred.ttl(chave)).to be_within(10).of(1.hour.to_i)

      Redis::Alfred.expire(chave, 60)
      expect(erros.tentar?(cpf)).to be(false)
      expect(erros.livres([cpf])).to be_empty
      expect(Redis::Alfred.ttl(chave)).to be <= 60

      Redis::Alfred.delete(chave)
      expect(erros.livres([cpf])).to eq([cpf])
    end

    it 'quem já foi reconhecido segue sendo atendido, e o que bate não gasta tentativa' do
      dele = conversa(create(:channel_instagram, account: account).inbox, contato)
      disse(dele, "Meu CPF é #{cpf}")
      expect(situacao(dele, **certo)).to eq('seguros')

      5.times do
        outra = no_site
        disse(outra, "Meu CPF é #{cpf}")
        expect(situacao(outra, cpf: cpf, placa: 'XYZ9A87')).to eq('nao_bateu')
      end
      expect(situacao(dele)).to eq('seguros')
    end
  end
end

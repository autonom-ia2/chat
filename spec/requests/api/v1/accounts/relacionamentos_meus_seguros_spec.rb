require 'rails_helper'

# "Mandar seguros para Marina" (#4145): um toque na conversa ou na ficha. Os dados são fictícios; a Meta é dublê.
RSpec.describe 'Relacionamentos: Meus seguros', type: :request do
  let(:account) { conta_com_carteira(locale: 'pt_BR', name: 'Corretora Exemplo') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:marina) { create(:contact, account: account, name: 'Marina Exemplo', phone_number: '+5511900000051') }
  let(:endereco) { "/api/v1/accounts/#{account.id}/relacionamentos/pessoas/#{marina.id}/meus_seguros" }

  def pedir(verbo, corpo = nil, quem: admin)
    process(verbo, endereco, params: corpo, headers: quem.create_new_auth_token, as: :json)
    response.parsed_body
  end

  def fora_da_janela!
    allow(Conversations::MessageWindowService).to receive(:new).and_return(instance_double(Conversations::MessageWindowService, can_reply?: false))
  end

  def link = Carteira::LinkDosSeguros.last

  # Uma conversa do WhatsApp em que a Marina acabou de escrever.
  def conversa_no_whatsapp(caixa = caixa_oficial(account))
    create(:conversation, account: account, contact: marina, inbox: caixa).tap do |conversa|
      create(:message, account: account, inbox: caixa, conversation: conversa, message_type: :incoming, content: 'Oi')
    end
  end

  context 'with um seguro que se pode conferir' do
    before { criar_apolice(marina, dono_documento: '10020030088', segurado_nascimento: '1985-03-14') }

    it 'manda na conversa aberta, em nome de quem tocou, e o estado muda de enviado para aberto', :aggregate_failures do
      conversa = conversa_no_whatsapp
      expect(pedir(:get)).to eq('aparece' => true, 'nome' => 'Marina', 'faltaDado' => false, 'peloMeu' => nil, 'ultimo' => nil)

      expect(pedir(:post, {})).to include('abrir' => nil, 'ultimo' => a_hash_including('como' => 'enviado'))
      mensagem = conversa.messages.outgoing.sole
      expect(mensagem.sender).to eq(admin)
      expect(mensagem.content).to include('Marina', 'Corretora Exemplo', "/meus-seguros/#{link.publico}#")
      # O que se guarda do link não abre a página.
      segredo = mensagem.content.split('#').last.split.first
      expect(link.attributes.values.map(&:to_s)).not_to include(segredo)
      expect(Carteira::LinkDosSeguros.com(link.publico, segredo)).to eq(link)

      link.abriu!
      expect(pedir(:get)['ultimo']['como']).to eq('aberto')
    end

    # Sem agente na conta, é o link que libera a leitura: ela é pedida depois de ele existir.
    it 'o primeiro link já deixa o PDF na fila da leitura, sem agente na conta', :aggregate_failures do
      conversa_no_whatsapp
      guardar_pdf_na(Carteira::Apolice.find_by!(contact_id: marina.id))
      allow(Carteira::Coberturas).to receive(:confere?).and_return(true)
      expect { pedir(:post, {}) }.to have_enqueued_job(Carteira::LerCoberturasJob).once
      expect(Carteira::Coberturas.liberada?(account)).to be(false)
    end

    it 'com a fila da leitura fora do ar, o link que já saiu não vira erro', :aggregate_failures do
      conversa = conversa_no_whatsapp
      guardar_pdf_na(Carteira::Apolice.find_by!(contact_id: marina.id))
      allow(Carteira::Coberturas).to receive(:pedir).and_raise(RedisClient::CannotConnectError)
      expect(pedir(:post, {})).to include('ultimo' => a_hash_including('como' => 'enviado'))
      expect(response).to have_http_status(:ok)
      expect(conversa.messages.outgoing.count).to eq(1)
    end

    it 'sai na conversa que está na tela, e nunca em outro canal', :aggregate_failures do
      na_tela = conversa_no_whatsapp
      mais_nova = conversa_no_whatsapp(caixa_oficial(account, nome: 'Outra caixa'))
      do_site = create(:conversation, account: account, contact: marina)

      pedir(:post, { conversa: na_tela.display_id })
      expect([na_tela, mais_nova, do_site].map { |conversa| conversa.messages.outgoing.count }).to eq([1, 0, 0])
      na_tela.update!(last_activity_at: 1.hour.ago)
      pedir(:post, { conversa: do_site.display_id })
      expect([na_tela, mais_nova, do_site].map { |conversa| conversa.messages.outgoing.count }).to eq([1, 1, 0])
    end

    it 'o contato sem nome não é chamado pelo telefone', :aggregate_failures do
      marina.update!(name: '+55 11 90000-0051')
      conversa = conversa_no_whatsapp
      expect(pedir(:post, {})['nome']).to be_nil
      expect(conversa.messages.outgoing.sole.content).not_to include('+55')
    end

    it 'cancelar derruba todos os links da pessoa', :aggregate_failures do
      links = Array.new(2) { Carteira::LinkDosSeguros.criar!(marina) }
      expect(pedir(:delete)['ultimo']).to be_nil
      expect(links.map { |item| item.reload.vale? }).to eq([false, false])
    end

    it 'fora das 24 horas, sai pelo modelo aprovado', :aggregate_failures do
      caixa = caixa_oficial(account)
      aprovar_modelos(caixa, 'meus_seguros')
      conversa = create(:conversation, account: account, contact: marina, inbox: caixa)
      fora_da_janela!

      expect(pedir(:get)['peloMeu']).to be_nil
      pedir(:post, {})
      mensagem = conversa.messages.outgoing.sole
      expect(mensagem.additional_attributes['template_params']).to include('name' => 'meus_seguros_v1')
      expect(mensagem.content).to include('Oi, Marina! Aqui é da Corretora Exemplo.', "/meus-seguros/#{link.publico}#")
    end

    it 'se a Meta passou o modelo para propaganda, quem recusou mensagens não o recebe', :aggregate_failures do
      caixa = caixa_oficial(account)
      aprovar_modelos(caixa, 'meus_seguros')
      como_propaganda = caixa.channel.message_templates.map { |modelo| modelo.merge('category' => 'MARKETING') }
      caixa.channel.update_columns(message_templates: como_propaganda) # rubocop:disable Rails/SkipsModelValidations
      marina.update!(opted_out_at: Time.current, opt_out_source: 'manual')
      create(:conversation, account: account, contact: marina, inbox: caixa)
      fora_da_janela!

      expect(pedir(:get)['peloMeu']).to eq('fora_da_janela')
      expect(pedir(:post, {})['abrir']).to start_with('https://wa.me/')
    end

    it 'sem o modelo, abre o WhatsApp de quem atende com a mensagem pronta, e não diz que enviou', :aggregate_failures do
      expect(pedir(:get)['peloMeu']).to eq('sem_conversa')
      corpo = pedir(:post, {})
      expect(corpo['abrir']).to start_with('https://wa.me/5511900000051?text=')
      expect(corpo['ultimo']['como']).to eq('criado')
      expect(Message.count).to eq(0)
    end

    it 'sem conversa nem celular, recusa com o código que a tela explica' do
      marina.update!(phone_number: nil)
      pedir(:post, {})
      expect([response.status, response.parsed_body['error'], Carteira::LinkDosSeguros.count]).to eq([422, 'sem_telefone', 0])
    end
  end

  it 'sem dado para conferir, pede o CPF, guarda na ficha e manda', :aggregate_failures do
    criar_apolice(marina)
    conversa_no_whatsapp
    expect(pedir(:get)['faltaDado']).to be(true)
    expect(pedir(:post, {})['error']).to eq('falta_dado')
    expect(pedir(:post, { cpf: '100.200.300-00' })['error']).to eq('cpf_invalido')

    expect(pedir(:post, { cpf: '100.200.300-88' })['ultimo']['como']).to eq('enviado')
    expect(Relacionamentos::Documentos.new(account).ler(marina).valor).to eq('10020030088')
  end

  it 'não aparece para quem não tem seguro na página, e não existe fora da carteira', :aggregate_failures do
    expect(pedir(:get)).to eq('aparece' => false)
    sem_a_carteira!(account)
    pedir(:get)
    expect(response).to have_http_status(:not_found)
  end

  it 'a pessoa de outra conta não é encontrada' do
    outra = create(:contact, account: conta_com_carteira)
    get "/api/v1/accounts/#{account.id}/relacionamentos/pessoas/#{outra.id}/meus_seguros", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end
end

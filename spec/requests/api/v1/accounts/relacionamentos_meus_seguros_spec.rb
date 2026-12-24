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

  context 'with um seguro que se pode conferir' do
    before { criar_apolice(marina, dono_documento: '10020030088', segurado_nascimento: '1985-03-14') }

    it 'manda na conversa aberta, em nome de quem tocou, e o estado muda de enviado para aberto', :aggregate_failures do
      conversa = create(:conversation, account: account, contact: marina)
      expect(pedir(:get)).to eq('aparece' => true, 'faltaDado' => false, 'peloMeu' => nil, 'ultimo' => nil)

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
    create(:conversation, account: account, contact: marina)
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

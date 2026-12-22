require 'rails_helper'

# #4009: quem comentou é próximo do dono. Antes de tudo, uma pergunta: conversa pessoal ou da empresa? O pessoal, a dúvida e a
# falha ficam com o dono; o da empresa segue como o de qualquer cliente. O Registro e o Classificador são os de verdade; o
# modelo, a Meta e a escrita são dublados.
RSpec.describe Crm::MetaAds::ComentariosIa::Cuidar do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account, relacao: :proxima) }
  let(:modelo) { instance_double(Crm::Ai::ResponsesClient) }
  let(:pedidos) { [] }
  let(:respostas) { { assunto: { assunto: 'empresa', certeza: 0.95 }, decisao: { decision: 'private', certainty: 0.95, reason: 'x' } } }
  # O que a IA disse da legenda (#4039): sem convite, o Classificador faz uma pergunta só.
  let(:convida) { false }
  let(:conversa) { class_double(Crm::MetaAds::ComentariosIa::Conversa, anotar!: nil, para_voce!: nil) }
  let(:conversation) { instance_double(Conversation, id: nil, created_at: 1.minute.from_now) }
  let(:rede) do
    instance_double(Crm::MetaAds::ComentariosIa::Rede::Instagram,
                    responder: true, esconder: true, privado_disponivel?: true, legenda: 'Comente GUIA', ler_pai: 'Tem em azul?',
                    ler: { text: 'GUIA', from_name: 'ana.exemplo' },
                    privado: Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: true, conversation: conversation))
  end

  before do
    create(:crm_meta_ads_comment_care, account: account, target_id: '1790')
    account.enable_features!(described_class::FLAG, 'contato_relacao', 'agente_sabe_quem_fala')
    create(:contact_inbox, contact: contact, inbox: inbox, source_id: 'igsid-1')
    allow(Crm::Ai::Config).to receive(:enabled?).and_return(true)
    allow(Crm::MetaAds::ComentariosIa::ChaveDaConta).to receive(:de).and_return({ api_key: 'x', source: :hook })
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(modelo)
    allow(modelo).to receive(:create) do |**pedido|
      pedidos << pedido
      resposta = respostas[pergunta_de(pedido)]
      resposta.is_a?(Exception) ? raise(resposta) : { text: resposta.to_json }
    end
    allow(Crm::MetaAds::ComentariosIa::ConviteDaLegenda).to receive(:new)
      .and_return(instance_double(Crm::MetaAds::ComentariosIa::ConviteDaLegenda, convida?: convida))
    allow(Crm::MetaAds::ComentariosIa::Escrita).to receive(:new)
      .and_return(instance_double(Crm::MetaAds::ComentariosIa::Escrita, textos: { privado: 'Aqui está.', publico: 'Te mandei!' }))
  end

  def pergunta_de(pedido)
    { Crm::MetaAds::ComentariosIa::AssuntoPessoal::INSTRUCAO => :assunto,
      Crm::MetaAds::ComentariosIa::AceiteDoConvite::INSTRUCOES => :aceite }.fetch(pedido[:instructions], :decisao)
  end

  def perguntas = pedidos.map { |pedido| pergunta_de(pedido) }

  def cuidar(ultima_tentativa: false, **mudancas)
    comentario = Crm::MetaAds::ComentariosIa::Comentario.new(
      network: 'instagram', account_id: account.id, inbox_id: inbox.id, owner_id: 'ig-1', post_id: '1790', comment_id: 'c-1',
      from_id: 'igsid-1', created_time: 1.minute.ago, **mudancas
    )
    described_class.new(comentario, rede: rede, conversa: conversa).call(ultima_tentativa: ultima_tentativa)
  end

  def acoes = Crm::MetaAdsCommentAction.order(:id).pluck(:action)

  def nada_saiu
    expect(rede).not_to have_received(:privado)
    expect(rede).not_to have_received(:responder)
    expect(rede).not_to have_received(:esconder)
  end

  it 'conversa pessoal: fica com o dono, sem resposta, e a outra pergunta nem é feita', :aggregate_failures do
    respostas[:assunto] = { assunto: 'pessoal', certeza: 0.9 }

    cuidar

    expect(perguntas).to eq(%i[assunto])
    expect(acoes).to eq(%w[ai_seen close_person_topic kept_for_owner])
    nada_saiu
  end

  it 'na dúvida, com a IA fora do ar ou sem a chave da conta: fica com o dono, sem resposta', :aggregate_failures do
    respostas[:assunto] = { assunto: 'empresa', certeza: 0.69 }
    cuidar
    respostas[:assunto] = Crm::Ai::ResponsesClient::Error.new('network_timeout')
    cuidar(comment_id: 'c-2')
    allow(Crm::MetaAds::ComentariosIa::ChaveDaConta).to receive(:de).and_return(nil)
    cuidar(comment_id: 'c-3')

    expect(perguntas).to eq(%i[assunto assunto])
    expect(Crm::MetaAdsCommentAction.where(action: 'ai_unread').pluck(:comment_id)).to contain_exactly('c-1', 'c-2', 'c-3')
    nada_saiu
  end

  it 'sem rede para fazer a pergunta: fica com o dono na hora, no "Esperando você", sem nova tentativa', :aggregate_failures do
    respostas[:assunto] = Errno::EADDRNOTAVAIL.new

    expect { cuidar }.not_to raise_error

    expect(acoes).to eq(%w[ai_seen ai_unread])
    expect(Crm::MetaAds::ComentariosIa::Esperando::COM_O_DONO).to include('ai_unread')
    nada_saiu
  end

  it 'sem rede na segunda pergunta: o erro sobe, a leitura sai, e a nova tentativa não paga a primeira de novo', :aggregate_failures do
    respostas[:decisao] = Errno::EADDRNOTAVAIL.new
    expect { cuidar }.to raise_error(Errno::EADDRNOTAVAIL)
    expect(acoes).to eq(%w[close_person_topic])

    respostas[:decisao] = { decision: 'private', certainty: 0.95, reason: 'x' }
    cuidar

    expect(perguntas).to eq(%i[assunto decisao decisao])
    expect(rede).to have_received(:privado).once
  end

  it 'da empresa: segue com o mesmo pedido de qualquer cliente, e o material sai', :aggregate_failures do
    cuidar
    contact.update!(relacao: :interessado)
    cuidar(comment_id: 'c-2')

    expect(perguntas).to eq(%i[assunto decisao decisao])
    expect(pedidos.second).to eq(pedidos.third)
    expect(rede).to have_received(:privado).once
    expect(rede).to have_received(:responder).with('Te mandei!').once
  end

  it 'da empresa, mas o Classificador não responderia: fica com o dono, com a escolha dele gravada', :aggregate_failures do
    respostas[:decisao] = { decision: 'no_reply', certainty: 0.98, reason: 'x' }

    cuidar

    expect(acoes).to eq(%w[ai_seen close_person_topic kept_for_owner])
    expect(Crm::MetaAdsCommentAction.find_by(action: 'ai_seen')).to have_attributes(ai_decision: 'no_reply', ai_confidence: BigDecimal('0.98'))
    expect(Crm::MetaAds::ComentariosIa::Esperando::COM_O_DONO).to include('kept_for_owner')
    nada_saiu
  end

  it 'o "não responder" de quem não é próximo continua sem deixar nada para o dono', :aggregate_failures do
    contact.update!(relacao: :interessado)
    respostas[:decisao] = { decision: 'no_reply', certainty: 0.98, reason: 'x' }

    cuidar

    expect(acoes).to eq(%w[ai_seen])
    nada_saiu
  end

  it 'a resposta a um comentário leva o de cima para a pergunta' do
    cuidar(parent_id: 'c-0')

    expect(JSON.parse(pedidos.first[:input])).to include('comentario_de_cima' => 'Tem em azul?', 'legenda' => 'Comente GUIA')
  end

  it 'o job repetido não pergunta de novo nem troca o assunto já gravado', :aggregate_failures do
    respostas[:decisao] = Crm::Ai::ResponsesClient::Error.new('network_timeout')
    expect { cuidar }.to raise_error(Crm::MetaAds::ComentariosIa::Classificador::Indisponivel)

    respostas.merge!(assunto: { assunto: 'pessoal', certeza: 0.99 }, decisao: { decision: 'private', certainty: 0.95, reason: 'x' })
    cuidar

    expect(perguntas).to eq(%i[assunto decisao decisao])
    expect(Crm::MetaAdsCommentAction.where(action: 'close_person_topic').pluck(:ai_decision)).to eq(['empresa'])
    expect(rede).to have_received(:privado).once
  end

  it 'o comentário editado entre uma tentativa e outra fica com o dono, sem nova pergunta', :aggregate_failures do
    respostas[:decisao] = Crm::Ai::ResponsesClient::Error.new('network_timeout')
    expect { cuidar }.to raise_error(Crm::MetaAds::ComentariosIa::Classificador::Indisponivel)

    allow(rede).to receive(:ler).and_return({ text: 'Saudade de você', from_name: 'ana.exemplo' })
    cuidar

    expect(perguntas).to eq(%i[assunto decisao])
    expect(acoes).to eq(%w[close_person_topic ai_seen ai_unread])
    nada_saiu
  end

  it 'a Meta não responde à legenda: nada é perguntado, e o job tenta de novo', :aggregate_failures do
    allow(rede).to receive(:legenda).and_raise(Crm::MetaAds::ComentariosIa::Rede::Indisponivel)

    expect { cuidar }.to raise_error(Crm::MetaAds::ComentariosIa::Rede::Indisponivel)
    expect(pedidos).to be_empty
    expect(acoes).to be_empty
  end

  # #4039: num post que convida, há uma segunda leitura, e o pedido feito numa resposta abre a conversa. O recado pessoal não passa por
  # nenhuma das duas.
  describe 'numa resposta, num post que convida a comentar (#4039)' do
    let(:convida) { true }

    before do
      Crm::MetaAdsCommentCare.sole.update!(modes: [Crm::MetaAdsCommentCare::NO_COMENTARIO])
      respostas.merge!(decisao: { decision: 'no_reply', certainty: 0.95, reason: 'x' }, aceite: { accepted: true, certainty: 0.95, reason: 'x' })
    end

    it 'recado pessoal, ou a dúvida: nem a segunda leitura nem a conversa, também na última tentativa', :aggregate_failures do
      respostas[:assunto] = { assunto: 'pessoal', certeza: 0.9 }
      cuidar(parent_id: 'c-0')
      respostas[:assunto] = Crm::Ai::ResponsesClient::Error.new('network_timeout')
      cuidar(comment_id: 'c-2', parent_id: 'c-0', ultima_tentativa: true)

      expect(perguntas).to eq(%i[assunto assunto])
      expect(Crm::MetaAdsCommentAction.find_by!(comment_id: 'c-1', action: 'kept_for_owner').conversation_id).to be_nil
      expect(acoes).not_to include('to_you')
      expect(conversa).not_to have_received(:para_voce!)
      nada_saiu
    end

    it 'pedido do material: passa pela segunda leitura, e a conversa abre, como a de qualquer cliente', :aggregate_failures do
      cuidar(parent_id: 'c-0')

      expect(perguntas).to eq(%i[assunto decisao aceite])
      expect(conversa).to have_received(:para_voce!).with(have_attributes(comment_id: 'c-1'), anything, 'material_request').once
      expect(acoes).to eq(%w[ai_seen close_person_topic kept_for_owner])
      nada_saiu
    end
  end

  it 'com a chave da pessoa próxima desligada, ou com outra relação, a pergunta não existe', :aggregate_failures do
    account.disable_features!('agente_sabe_quem_fala')
    cuidar
    account.enable_features!('agente_sabe_quem_fala')
    contact.update!(relacao: :parceiro)
    cuidar(comment_id: 'c-2')

    expect(perguntas).to eq(%i[decisao decisao])
  end
end

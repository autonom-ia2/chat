require 'rails_helper'

# #3489: o privado do agente que o dono manda num comentário que a IA deixou com ele.
RSpec.describe Crm::MetaAds::ComentariosIa::CuidarPeloDono do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let!(:care) { create(:crm_meta_ads_comment_care, account: account, target_id: '1790') }
  let(:rede) do
    instance_double(Crm::MetaAds::ComentariosIa::Rede::Facebook, responder: true, privado_disponivel?: true, legenda: nil, ler_pai: nil)
  end
  let(:conversa) { class_double(Crm::MetaAds::ComentariosIa::Conversa) }
  let(:registro) { class_double(Crm::MetaAds::ComentariosIa::Registro) }
  let(:conversation) { instance_double(Conversation, id: 77, created_at: 1.minute.from_now) }
  let(:enviado) { Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: true, conversation: conversation) }

  def comentario(**mudancas)
    Crm::MetaAds::ComentariosIa::Comentario.new(
      network: 'instagram', account_id: account.id, inbox_id: inbox.id, owner_id: 'ig-1', post_id: '1790', ad_id: nil,
      comment_id: 'c-1', parent_id: nil, from_id: 'igsid-1', created_time: 1.hour.ago, **mudancas
    )
  end

  def lido
    comentario.lido(text: 'Music', from_name: 'rany')
  end

  def mandar(item = comentario)
    described_class.new(item, care_id: care.id, rede: rede, conversa: conversa, registro: registro).call
  end

  before do
    account.enable_features!(described_class::FLAG)
    allow(registro).to receive_messages(reservar!: false, gravar!: true, vincular!: 1, soltar!: 1, vez: 0, reservar_pessoa!: true,
                                        soltar_pessoa!: 1, soltar_com_o_dono!: 3, conversa_do_dono: nil, soltar_pessoa_do_comentario!: 1)
    allow(conversa).to receive_messages(anotar!: conversation, para_voce!: conversation)
    allow(rede).to receive_messages(privado: enviado, ler: { text: 'Music', from_name: 'rany' })
    allow(Crm::MetaAdsCommentAction).to receive(:exists?).and_return(false)
    allow(SeusPosts::Leitura).to receive(:esquecer_esperando)
  end

  it 'manda o privado sem perguntar à IA, troca o motivo antigo, abre a conversa e responde no comentário' do
    mandar

    expect(rede).to have_received(:privado).with(care, texto: nil)
    expect(registro).to have_received(:soltar_com_o_dono!).with(lido)
    expect(conversa).to have_received(:anotar!).with(conversation, lido, care, nova: true)
    expect(registro).to have_received(:vincular!).with(lido, 'private_reply', conversation)
    expect(rede).to have_received(:responder).with(care.phrases.first)
  end

  it 'o comentário que a IA nunca leu passa a ser do dono: reserva a leitura e a IA não decide por cima' do
    allow(registro).to receive(:reservar!).and_return(true)

    mandar

    expect(registro).to have_received(:reservar!).with(comentario)
    expect(rede).to have_received(:privado)
  end

  it 'o comentário já lido pela IA (o caso comum): segue sem soltar a leitura' do
    mandar

    expect(registro).not_to have_received(:soltar!)
  end

  it 'a Meta não deixa ler o comentário (apagado): nada é enviado, nada é trocado, e a leitura que este toque reservou sai' do
    allow(rede).to receive(:ler).and_return(nil)
    allow(registro).to receive(:reservar!).and_return(true)

    mandar

    expect(rede).not_to have_received(:privado)
    expect(registro).not_to have_received(:soltar_com_o_dono!)
    expect(registro).to have_received(:soltar!).with(comentario, 'ai_seen')
  end

  it 'sem saber quem comentou: não manda, não grava "não cuidei" por cima do motivo de antes' do
    allow(rede).to receive(:ler).and_return({ text: 'Music', from_name: 'rany' })

    mandar(comentario(from_id: nil))

    expect(rede).not_to have_received(:privado)
    expect(registro).not_to have_received(:gravar!)
  end

  it 'o cuidado é o da tela em que o dono tocou (care_id), não o que o motor acharia pelo post' do
    outro = create(:crm_meta_ads_comment_care, account: account, target_kind: 'ad', target_id: '120', post_ids: ['1790'], network: 'instagram')
    allow(Crm::MetaAds::ComentariosIa::Cuidar).to receive(:cuidado_de).and_return(outro)

    mandar

    expect(rede).to have_received(:privado).with(care, texto: nil)
  end

  it 'a mesma pessoa já recebeu o privado deste post: troca o motivo por "já recebeu" e não manda outro' do
    allow(registro).to receive(:reservar_pessoa!).and_return(false)

    mandar

    expect(rede).not_to have_received(:privado)
    expect(registro).to have_received(:soltar_com_o_dono!).with(lido)
    expect(registro).to have_received(:gravar!).with(lido, 'private_reply_already')
  end

  it 'cuidado pausado ou sem o modo privado: não manda' do
    care.update!(status: 'paused')

    mandar

    expect(rede).not_to have_received(:ler)
    expect(rede).not_to have_received(:privado)
  end

  it 'mais de 7 dias: a Meta não aceita mais, não chama a Meta' do
    mandar(comentario(created_time: 8.days.ago))

    expect(rede).not_to have_received(:ler)
    expect(rede).not_to have_received(:privado)
  end

  it 'a pessoa da equipe já agiu no comentário: o botão não passa por cima dela' do
    Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: 'c-1', action: 'reply', actor: 'user')
    allow(Crm::MetaAdsCommentAction).to receive(:exists?).and_call_original

    mandar

    expect(rede).not_to have_received(:privado)
  end

  it 'comentário da própria conta: não manda' do
    mandar(comentario(from_id: 'ig-1'))

    expect(rede).not_to have_received(:privado)
  end

  it 'a Meta recusou o privado: solta a pessoa, troca o motivo e a conversa vai para a equipe' do
    allow(rede).to receive(:privado).and_return(Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, erro: '190', codigo: 190))

    mandar

    expect(registro).to have_received(:soltar_pessoa!).with(lido)
    expect(registro).to have_received(:soltar_com_o_dono!).with(lido)
    expect(registro).to have_received(:gravar!).with(lido, 'private_reply_failed', conversation: conversation,
                                                                                    recusa: { codigo: 190 })
    expect(rede).not_to have_received(:responder)
  end

  it 'recusa depois de uma recusa (toque em "Tentar de novo"): reaproveita a conversa que já foi aberta para a equipe' do
    antiga = instance_double(Conversation, id: 70)
    allow(registro).to receive(:conversa_do_dono).and_return(antiga)
    allow(rede).to receive(:privado).and_return(Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, erro: '190', codigo: 190))

    mandar

    expect(conversa).not_to have_received(:para_voce!)
    expect(registro).to have_received(:gravar!).with(lido, 'private_reply_failed', conversation: antiga, recusa: { codigo: 190 })
  end

  it 'a Meta não respondeu: pode ter saído, a pessoa continua reservada e o dono confere no Direct' do
    allow(rede).to receive(:privado).and_return(Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, talvez_entregue: true))

    mandar

    expect(registro).not_to have_received(:soltar_pessoa!)
    expect(registro).to have_received(:gravar!).with(lido, 'private_reply_unsure', conversation: conversation)
  end

  it 'outro envio já saiu ou está saindo (toque duplo): não troca nada e não grava falha' do
    allow(rede).to receive(:privado)
      .and_return(Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, erro: Crm::MetaAds::ComentariosIa::Rede::JA_FEITO))

    mandar

    expect(registro).not_to have_received(:soltar_com_o_dono!)
    expect(registro).not_to have_received(:soltar_pessoa!)
    expect(registro).not_to have_received(:gravar!)
  end

  it 'erro antes de agir na Meta, com a leitura reservada agora: solta a leitura e sobe' do
    allow(registro).to receive(:reservar!).and_return(true)
    allow(registro).to receive(:reservar_pessoa!).and_raise(ActiveRecord::RecordInvalid)

    expect { mandar }.to raise_error(ActiveRecord::RecordInvalid)
    expect(registro).to have_received(:soltar!).with(lido, 'ai_seen')
    expect(registro).to have_received(:soltar_pessoa_do_comentario!).with(lido)
  end

  it 'com a IA escrevendo, o texto dela vai; sem saber o que dizer, vai o do dono' do
    escrita = instance_double(Crm::MetaAds::ComentariosIa::Escrita)
    allow(Crm::MetaAds::ComentariosIa::Escrita).to receive_messages(ligada?: true, new: escrita)
    allow(Crm::MetaAds::ComentariosIa::Foto).to receive(:texto_para_ia)
    allow(escrita).to receive(:textos).and_return({ dono: true })

    mandar

    expect(rede).to have_received(:privado).with(care, texto: nil)
    expect(rede).to have_received(:responder).with(care.phrases.first)
  end

  it 'a IA fora do ar na escrita: o dono já decidiu, vai o que ele escreveu' do
    allow(Crm::MetaAds::ComentariosIa::Escrita).to receive(:ligada?).and_return(true)
    allow(Crm::MetaAds::ComentariosIa::Escrita).to receive(:new).and_raise(Crm::MetaAds::ComentariosIa::Classificador::Erro)
    allow(Crm::MetaAds::ComentariosIa::Foto).to receive(:texto_para_ia)

    mandar

    expect(rede).to have_received(:privado).with(care, texto: nil)
  end
end

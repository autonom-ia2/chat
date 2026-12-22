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

  let(:criado_em) { 1.hour.ago }

  def comentario(**mudancas)
    Crm::MetaAds::ComentariosIa::Comentario.new(
      network: 'instagram', account_id: account.id, inbox_id: inbox.id, owner_id: 'ig-1', post_id: '1790', ad_id: nil,
      comment_id: 'c-1', parent_id: nil, from_id: 'igsid-1', created_time: criado_em, **mudancas
    )
  end

  def lido
    comentario.lido(text: 'Music', from_name: 'rany')
  end

  def linha_da_ia(acao, quando: Time.current, **extras)
    Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: 'c-1', action: acao, actor: 'ai', **extras)
                             .tap { |linha| linha.update_columns(at: quando) } # rubocop:disable Rails/SkipsModelValidations
  end

  def mandar(item = comentario)
    described_class.new(item, care_id: care.id, rede: rede, conversa: conversa, registro: registro).call
  end

  def sem_nada_gravado
    Crm::MetaAdsCommentAction.delete_all
  end

  before do
    account.enable_features!(described_class::FLAG)
    # O caso comum: a IA leu o comentário e não cuidou, e ele está com o dono.
    linha_da_ia('ai_seen', quando: 1.hour.ago)
    linha_da_ia('ai_unread', quando: 1.hour.ago)
    allow(registro).to receive_messages(reservar!: false, gravar!: true, vincular!: 1, soltar!: 1, vez: 0, soltar_pessoa!: 1,
                                        soltar_com_o_dono!: 3, conversa_do_dono: nil, tentou_pelo_dono!: nil,
                                        reservar_pessoa_do_dono!: :nova)
    allow(conversa).to receive_messages(anotar!: conversation, para_voce!: conversation)
    allow(rede).to receive_messages(privado: enviado, ler: { text: 'Music', from_name: 'rany' })
    allow(SeusPosts::Leitura).to receive(:esquecer_esperando)
  end

  it 'manda o privado sem perguntar à IA, troca o motivo antigo, abre a conversa, responde no comentário e marca o pedido como acabado' do
    mandar

    expect(rede).to have_received(:privado).with(care, texto: nil)
    expect(registro).to have_received(:soltar_com_o_dono!).with(lido)
    expect(conversa).to have_received(:anotar!).with(conversation, lido, care, nova: true)
    expect(registro).to have_received(:vincular!).with(lido, 'private_reply', conversation)
    expect(rede).to have_received(:responder).with(care.phrases.first)
    expect(registro).to have_received(:tentou_pelo_dono!).with(lido, enviou: false, ja_enviou: false)
  end

  it 'limite de mensagens por hora da Meta (#4010): o pedido do dono espera a vez, sem virar recusa', :aggregate_failures do
    espera = Crm::MetaAds::ComentariosIa::EsperaDoLimite
    allow(espera).to receive_messages(entrar!: nil)
    allow(rede).to receive(:privado).and_return(Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, codigo: 80_002, http: 400))

    mandar

    expect(espera).to have_received(:entrar!).with(lido, care: care, decisao: 'private', de_novo: true, limite: true, primeira: true)
    expect(registro).not_to have_received(:soltar_pessoa!)
    expect(conversa).not_to have_received(:para_voce!)
  end

  it 'com gente esperando o limite (#4010), o pedido do dono não passa na frente: entra na fila antes de escrever', :aggregate_failures do
    espera = Crm::MetaAds::ComentariosIa::EsperaDoLimite
    allow(espera).to receive_messages(gente_na_vez?: true, entrar!: nil)

    mandar

    expect(rede).not_to have_received(:privado)
    expect(espera).to have_received(:entrar!).with(lido, care: care, decisao: 'private', de_novo: true, limite: false, primeira: true)
    expect(registro).to have_received(:tentou_pelo_dono!).with(lido, enviou: false, ja_enviou: false)
  end

  it 'o comentário que a IA nunca leu passa a ser do dono: reserva a leitura e a IA não decide por cima' do
    sem_nada_gravado
    allow(registro).to receive(:reservar!).and_return(true)

    mandar

    expect(registro).to have_received(:reservar!).with(comentario)
    expect(rede).to have_received(:privado)
  end

  it 'o comentário já lido pela IA (o caso comum): segue sem soltar a leitura' do
    mandar

    expect(registro).not_to have_received(:soltar!)
  end

  it 'a IA leu há pouco e ainda não gravou desfecho (decidindo agora): não manda e marca o pedido como acabado' do
    Crm::MetaAdsCommentAction.where(action: 'ai_unread').delete_all
    Crm::MetaAdsCommentAction.where(action: 'ai_seen').update_all(at: 1.minute.ago) # rubocop:disable Rails/SkipsModelValidations

    mandar

    expect(rede).not_to have_received(:ler)
    expect(rede).not_to have_received(:privado)
    expect(registro).to have_received(:tentou_pelo_dono!)
  end

  it 'a IA leu e deixou para o dono sem desfecho, há mais que a espera dela: o dono pode mandar' do
    Crm::MetaAdsCommentAction.where(action: 'ai_unread').delete_all
    Crm::MetaAdsCommentAction.where(action: 'ai_seen').update_all(at: 11.minutes.ago) # rubocop:disable Rails/SkipsModelValidations

    mandar

    expect(rede).to have_received(:privado)
  end

  it 'a IA toma o comentário entre o pedido e a reserva: o dono não manda por cima dela' do
    sem_nada_gravado
    allow(registro).to receive(:reservar!) do
      linha_da_ia('ai_seen')
      false
    end

    mandar

    expect(rede).not_to have_received(:privado)
    expect(registro).to have_received(:tentou_pelo_dono!)
  end

  it 'a Meta não deixa ler o comentário (apagado): nada é enviado, nada é trocado, e a leitura que este pedido reservou sai' do
    sem_nada_gravado
    allow(rede).to receive(:ler).and_return(nil)
    allow(registro).to receive(:reservar!).and_return(true)

    mandar

    expect(rede).not_to have_received(:privado)
    expect(registro).not_to have_received(:soltar_com_o_dono!)
    expect(registro).to have_received(:soltar!).with(comentario, 'ai_seen')
    expect(registro).to have_received(:tentou_pelo_dono!)
  end

  it 'sem saber quem comentou: não manda, não grava "não cuidei" por cima do motivo de antes, e marca o pedido como acabado' do
    mandar(comentario(from_id: nil))

    expect(rede).not_to have_received(:privado)
    expect(registro).not_to have_received(:gravar!)
    expect(registro).to have_received(:tentou_pelo_dono!)
  end

  it 'o cuidado é o da tela em que o dono tocou (care_id), não o que o motor acharia pelo post' do
    outro = create(:crm_meta_ads_comment_care, account: account, target_kind: 'ad', target_id: '120', post_ids: ['1790'], network: 'instagram')
    allow(Crm::MetaAds::ComentariosIa::Cuidar).to receive(:cuidado_de).and_return(outro)

    mandar

    expect(rede).to have_received(:privado).with(care, texto: nil)
  end

  it 'a mesma pessoa já recebeu o privado deste post: troca o motivo por "já recebeu" e não manda outro' do
    allow(registro).to receive(:reservar_pessoa_do_dono!).and_return(nil)

    mandar

    expect(rede).not_to have_received(:privado)
    expect(registro).to have_received(:soltar_com_o_dono!).with(lido)
    expect(registro).to have_received(:gravar!).with(lido, 'private_reply_already')
  end

  describe 'os guardas da régua (os mesmos do botão)' do
    it 'cuidado pausado entre o toque e o envio: não lê, não manda, marca o pedido como acabado' do
      care.update!(status: 'paused')

      mandar

      expect(rede).not_to have_received(:ler)
      expect(rede).not_to have_received(:privado)
      expect(registro).to have_received(:tentou_pelo_dono!)
    end

    it 'cuidado sem o modo privado: não manda' do
      care.update!(modes: [Crm::MetaAdsCommentCare::NO_COMENTARIO])

      mandar

      expect(rede).not_to have_received(:privado)
    end

    it 'mais de 7 dias: a Meta não aceita mais, não chama a Meta' do
      mandar(comentario(created_time: 8.days.ago))

      expect(rede).not_to have_received(:ler)
      expect(rede).not_to have_received(:privado)
    end

    it 'a pessoa da equipe já agiu no comentário: o botão não passa por cima dela' do
      Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: 'c-1', action: 'reply', actor: 'user')

      mandar

      expect(rede).not_to have_received(:privado)
    end

    it 'o privado deste comentário já está reservado ou saiu (o motor, outro dono): não manda outro' do
      linha_da_ia('private_reply')

      mandar

      expect(rede).not_to have_received(:privado)
      expect(registro).to have_received(:tentou_pelo_dono!)
    end

    it 'a reserva do privado que ficou para trás (o worker caiu antes de chamar a Meta) não trava o dono' do
      linha_da_ia('private_reply', quando: 5.minutes.ago)

      mandar

      expect(rede).to have_received(:privado)
    end

    it 'reclamação (foi para a equipe): não manda' do
      linha_da_ia('to_you')
      Crm::MetaAdsCommentAction.where(action: 'ai_unread').delete_all

      mandar

      expect(rede).not_to have_received(:privado)
    end

    it 'comentário da própria conta: não manda' do
      mandar(comentario(from_id: 'ig-1'))

      expect(rede).not_to have_received(:privado)
    end
  end

  describe 'quando o envio não sai' do
    it 'a Meta recusou o privado: solta a pessoa que este pedido reservou, troca o motivo e a conversa vai para a equipe' do
      allow(rede).to receive(:privado).and_return(Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, erro: '190', codigo: 190))

      mandar

      expect(registro).to have_received(:soltar_pessoa!).with(lido)
      expect(registro).to have_received(:soltar_com_o_dono!).with(lido)
      expect(registro).to have_received(:gravar!)
        .with(lido, 'private_reply_failed', conversation: conversation, recusa: { codigo: 190 })
      expect(rede).not_to have_received(:responder)
      expect(registro).to have_received(:tentou_pelo_dono!).with(lido, enviou: true, ja_enviou: false)
    end

    it 'a pessoa que já estava reservada por outro envio deste comentário não é solta por uma recusa daqui' do
      allow(registro).to receive(:reservar_pessoa_do_dono!).and_return(:existente)
      allow(rede).to receive(:privado).and_return(Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, erro: '190', codigo: 190))

      mandar

      expect(registro).not_to have_received(:soltar_pessoa!)
    end

    it 'recusa depois de uma recusa (toque em "Tentar de novo"): reaproveita a conversa que já foi aberta para a equipe' do
      linha_da_ia('private_reply_failed')
      antiga = instance_double(Conversation, id: 70)
      allow(registro).to receive(:conversa_do_dono).and_return(antiga)
      allow(rede).to receive(:privado).and_return(Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: false, erro: '190', codigo: 190))

      mandar

      expect(conversa).not_to have_received(:para_voce!)
      expect(registro).to have_received(:gravar!).with(lido, 'private_reply_failed', conversation: antiga, recusa: { codigo: 190 })
      expect(registro).to have_received(:tentou_pelo_dono!).with(lido, enviou: true, ja_enviou: true)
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
      expect(registro).to have_received(:tentou_pelo_dono!)
    end

    it 'erro antes de agir na Meta, com a leitura e a pessoa reservadas agora: solta as duas, marca o pedido e sobe' do
      sem_nada_gravado
      allow(registro).to receive(:reservar!).and_return(true)
      allow(rede).to receive(:legenda).and_raise(ActiveRecord::RecordInvalid)
      allow(Crm::MetaAds::ComentariosIa::Escrita).to receive(:ligada?).and_return(true)
      allow(Crm::MetaAds::ComentariosIa::Foto).to receive(:texto_para_ia)

      expect { mandar }.to raise_error(ActiveRecord::RecordInvalid)
      expect(registro).to have_received(:soltar!).with(lido, 'ai_seen')
      expect(registro).to have_received(:soltar_pessoa!).with(lido)
      expect(registro).to have_received(:tentou_pelo_dono!)
    end

    it 'erro com a pessoa reservada por outro envio: não solta a que não é dele' do
      allow(registro).to receive(:reservar_pessoa_do_dono!).and_return(:existente)
      allow(rede).to receive(:privado).and_raise(ActiveRecord::StatementInvalid)
      allow(registro).to receive(:chamou_a_meta?).and_return(false)

      expect { mandar }.to raise_error(ActiveRecord::StatementInvalid)
      expect(registro).not_to have_received(:soltar_pessoa!)
    end

    it 'a Meta fora do ar na leitura: solta a leitura, sobe para o job tentar de novo, e ainda não marca o pedido como acabado' do
      sem_nada_gravado
      allow(registro).to receive(:reservar!).and_return(true)
      allow(rede).to receive(:ler).and_raise(Crm::MetaAds::ComentariosIa::Rede::Indisponivel)

      expect { mandar }.to raise_error(Crm::MetaAds::ComentariosIa::Rede::Indisponivel)
      expect(registro).to have_received(:soltar!).with(comentario, 'ai_seen')
      expect(registro).not_to have_received(:tentou_pelo_dono!)
    end
  end

  describe 'o texto' do
    it 'com a IA escrevendo, o texto dela vai; sem saber o que dizer, vai o do dono (e o motivo vai ao log)' do
      escrita = instance_double(Crm::MetaAds::ComentariosIa::Escrita)
      allow(Crm::MetaAds::ComentariosIa::Escrita).to receive_messages(ligada?: true, new: escrita)
      allow(Crm::MetaAds::ComentariosIa::Foto).to receive(:texto_para_ia)
      allow(escrita).to receive(:textos).and_return({ dono: true })
      allow(Rails.logger).to receive(:info)

      mandar

      expect(rede).to have_received(:privado).with(care, texto: nil)
      expect(rede).to have_received(:responder).with(care.phrases.first)
      expect(Rails.logger).to have_received(:info).with(a_string_including('não soube escrever').and(a_string_including('comment=c-1')))
    end

    it 'a IA fora do ar na escrita: o dono já decidiu, vai o que ele escreveu, e o motivo vai ao log sem o texto do cliente' do
      allow(Crm::MetaAds::ComentariosIa::Escrita).to receive(:ligada?).and_return(true)
      allow(Crm::MetaAds::ComentariosIa::Escrita).to receive(:new).and_raise(Crm::MetaAds::ComentariosIa::Classificador::Erro.new('unavailable'))
      allow(Crm::MetaAds::ComentariosIa::Foto).to receive(:texto_para_ia)
      allow(Rails.logger).to receive(:warn)

      mandar

      expect(rede).to have_received(:privado).with(care, texto: nil)
      expect(Rails.logger).to have_received(:warn)
        .with(a_string_including('Classificador::Erro').and(a_string_including('comment=c-1')).and(satisfy { |linha| linha.exclude?('Music') }))
    end
  end
end

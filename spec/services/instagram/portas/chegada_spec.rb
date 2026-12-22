require 'rails_helper'

# Quem abre o link do Direct (#4012): o código chega em três lugares, e só o nosso conta.
RSpec.describe Instagram::Portas::Chegada do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:porta) { create(:instagram_porta, :link, account: account, inbox: inbox) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:pessoa) { conversation.contact_inbox.source_id }
  let(:job) { Instagram::Portas::AbriuOLinkJob }
  let(:marca) { { described_class::MARCA => porta.id } }

  before { account.enable_features!('instagram_portas_de_entrada') }

  def evento(ref: porta.codigo, para: inbox.channel.instagram_id, **campos)
    { sender: { id: pessoa }, recipient: { id: para }, referral: { ref: ref, source: 'IGME-SOURCE-LINK', type: 'OPEN_THREAD' } }
      .merge(campos).with_indifferent_access
  end

  def boas_vindas
    conversation.messages.template
  end

  describe '.do_evento' do
    it 'reconhece o nosso código e deixa o resto para um job, com a hora do clique', :aggregate_failures do
      clique = 2.hours.ago.to_i
      com_hora = evento.merge(timestamp: clique * 1000)
      expect { described_class.do_evento(com_hora) }.to have_enqueued_job(job).with(porta.id, pessoa, clique)
      expect { described_class.do_evento(evento) }.to have_enqueued_job(job).with(porta.id, pessoa, be_within(5).of(Time.current.to_i)).once
    end

    it 'o clique que a Meta entrega com mais de um dia já não vale', :aggregate_failures do
      expect { described_class.do_evento(evento.merge(timestamp: 25.hours.ago.to_i)) }.not_to have_enqueued_job(job)
      expect(described_class.marca_da_mensagem(inbox, evento(message: { mid: 'm1', text: 'Oi' }).except(:referral))).to eq({})
    end

    it 'o clique entregue com atraso vale só o que resta do dia' do
      described_class.do_evento(evento.merge(timestamp: 23.hours.ago.to_i))

      expect(Redis::Alfred.ttl(described_class.chave(inbox.id, pessoa))).to be_between(1, 1.hour.to_i)
    end

    it 'quem abriu o link e depois tocou num anúncio, sem escrever entre os dois, veio pelo anúncio' do
      described_class.do_evento(evento)
      described_class.do_evento(evento(referral: { source: 'ADS', ad_id: '120200000000000001' }))

      expect(described_class.marca_da_mensagem(inbox, evento(message: { mid: 'm1', text: 'Oi' }).except(:referral))).to eq({})
    end

    it 'quem abriu o link e depois veio pelo link de outra ferramenta não é mais daqui', :aggregate_failures do
      sem_nada = evento(message: { mid: 'm1', text: 'Oi' }).except(:referral)
      described_class.do_evento(evento.merge(timestamp: 10.minutes.ago.to_i))
      described_class.do_evento(evento(ref: 'promo'))
      expect(described_class.marca_da_mensagem(inbox, sem_nada)).to eq({})

      described_class.do_evento(evento)
      expect(described_class.marca_da_mensagem(inbox, evento(message: { mid: 'm2', referral: { ref: 'promo' } }).except(:referral))).to eq({})
      expect(described_class.marca_da_mensagem(inbox, sem_nada)).to eq({})
    end

    it 'o anúncio tocado antes, entregue por último, não apaga o clique no link' do
      described_class.do_evento(evento.merge(timestamp: 10.minutes.ago.to_i))
      described_class.do_evento(evento(referral: { source: 'ADS', ad_id: '120200000000000001' }).merge(timestamp: 1.hour.ago.to_i))

      expect(described_class.marca_da_mensagem(inbox, evento(message: { mid: 'm1', text: 'Oi' }).except(:referral))).to eq(marca)
    end

    it 'o link aberto antes do anúncio, entregue por último, não vale', :aggregate_failures do
      described_class.do_evento(evento(referral: { source: 'ADS', ad_id: '120200000000000001' }).merge(timestamp: 10.minutes.ago.to_i))
      expect { described_class.do_evento(evento.merge(timestamp: 1.hour.ago.to_i)) }.not_to have_enqueued_job(job)

      expect(described_class.marca_da_mensagem(inbox, evento(message: { mid: 'm1', text: 'Oi' }).except(:referral))).to eq({})
    end

    it 'a mensagem que vem logo atrás, antes do job, já nasce marcada, e um clique vale uma mensagem', :aggregate_failures do
      mensagem = evento(message: { mid: 'm1', text: 'Oi' }).except(:referral)
      described_class.do_evento(evento)

      expect(described_class.marca_da_mensagem(inbox, mensagem)).to eq(marca)
      expect(described_class.marca_da_mensagem(inbox, mensagem)).to eq({})
    end

    it 'depois de gasto, nem o mesmo clique entregue de novo nem um mais velho voltam a valer', :aggregate_failures do
      mensagem = evento(message: { mid: 'm1', text: 'Oi' }).except(:referral)
      clique = evento.merge(timestamp: 10.minutes.ago.to_i)
      described_class.do_evento(clique)
      expect(described_class.marca_da_mensagem(inbox, mensagem)).to eq(marca)

      [clique, evento.merge(timestamp: 1.hour.ago.to_i)].each do |atrasado|
        expect { described_class.do_evento(atrasado) }.not_to have_enqueued_job(job)
      end
      expect(described_class.marca_da_mensagem(inbox, mensagem)).to eq({})

      described_class.do_evento(evento)
      expect(described_class.marca_da_mensagem(inbox, mensagem)).to eq(marca)
    end

    it 'o clique novo que chega enquanto o velho é gasto continua valendo', :aggregate_failures do
      mensagem = evento(message: { mid: 'm1', text: 'Oi' }).except(:referral)
      described_class.do_evento(evento.merge(timestamp: 10.minutes.ago.to_i))
      conexao = Redis::Alfred.with(&:itself)
      chegou = false
      # O EXEC responde nil quando outro job gravou a chave depois do WATCH.
      allow(conexao).to receive(:multi).and_wrap_original do |original, &bloco|
        next original.call(&bloco) if chegou

        chegou = true
        conexao.set(described_class.chave(inbox.id, pessoa), "#{porta.id}:#{1.minute.ago.to_i}")
        nil
      end

      expect(described_class.marca_da_mensagem(inbox, mensagem)).to eq(marca)
      expect(chegou).to be(true)
      expect(described_class.marca_da_mensagem(inbox, mensagem)).to eq(marca)
      expect(described_class.marca_da_mensagem(inbox, mensagem)).to eq({})
    end

    it 'o link aberto antes e entregue depois da mensagem que veio por um anúncio não vale', :aggregate_failures do
      porta
      do_anuncio = evento(message: { mid: 'm1', referral: { source: 'ADS', ad_id: '120200000000000001' } }).except(:referral)
      expect(described_class.marca_da_mensagem(inbox, do_anuncio.merge(timestamp: 10.minutes.ago.to_i * 1000))).to eq({})

      expect { described_class.do_evento(evento.merge(timestamp: 1.hour.ago.to_i)) }.not_to have_enqueued_job(job)
      expect(described_class.marca_da_mensagem(inbox, evento(message: { mid: 'm2', text: 'Oi' }).except(:referral))).to eq({})
    end

    it 'quem abriu o link de uma caixa e escreveu pelo de outra, no mesmo Instagram, veio pela outra', :aggregate_failures do
      described_class.do_evento(evento.merge(timestamp: 10.minutes.ago.to_i))
      outra = create(:instagram_porta, :link, account: account)
      pela_outra = evento(message: { mid: 'm1', referral: { ref: outra.codigo } }).except(:referral)

      expect(described_class.marca_da_mensagem(inbox, pela_outra)).to eq({})
      expect(described_class.marca_da_mensagem(inbox, evento(message: { mid: 'm2', text: 'Oi' }).except(:referral))).to eq({})
    end

    it 'o mesmo Instagram em duas contas: vale só o último link aberto', :aggregate_failures do
      outra_conta = create(:account)
      outra_conta.enable_features!('instagram_portas_de_entrada')
      outra_caixa = create(:channel_instagram, account: outra_conta, instagram_id: inbox.channel.instagram_id).inbox
      outra = create(:instagram_porta, :link, account: outra_conta, inbox: outra_caixa)
      described_class.do_evento(evento.merge(timestamp: 10.minutes.ago.to_i))
      described_class.do_evento(evento(ref: outra.codigo))
      mensagem = evento(message: { mid: 'm1', text: 'Oi' }).except(:referral)

      expect(described_class.marca_da_mensagem(inbox, mensagem)).to eq({})
      expect(described_class.marca_da_mensagem(outra_caixa, mensagem)).to eq(described_class::MARCA => outra.id)
    end

    it 'o anúncio que leva o nosso código no ref é anúncio', :aggregate_failures do
      anuncio = { ref: porta.codigo, source: 'ADS', ad_id: '120200000000000001' }

      expect { described_class.do_evento(evento(referral: anuncio)) }.not_to have_enqueued_job(job)
      expect(described_class.marca_da_mensagem(inbox, evento(message: { mid: 'm1', referral: anuncio }).except(:referral))).to eq({})
    end

    it 'sem Redis na hora de gastar o clique, a mensagem segue' do
      described_class.do_evento(evento)
      allow(Redis::Alfred).to receive(:with).and_raise(Redis::CannotConnectError)
      allow(Redis::Alfred).to receive(:get).and_return("#{porta.id}:#{1.minute.ago.to_i}")

      expect(described_class.marca_da_mensagem(inbox, evento(message: { mid: 'm1', text: 'Oi' }).except(:referral))).to eq(marca)
    end

    it 'com a flag desligada, o toque num anúncio não grava nada', :aggregate_failures do
      anuncio = evento(referral: { source: 'ADS', ad_id: '120200000000000001' })
      chave = described_class.chave(inbox.id, pessoa)
      porta
      account.disable_features!('instagram_portas_de_entrada')
      described_class.do_evento(anuncio)
      expect(Redis::Alfred.get(chave)).to be_nil

      account.enable_features!('instagram_portas_de_entrada')
      described_class.do_evento(anuncio)
      expect(Redis::Alfred.get(chave)).to be_present
    end

    it 'a mensagem de antes do clique, entregue atrasada, não gasta o clique', :aggregate_failures do
      described_class.do_evento(evento.merge(timestamp: 10.minutes.ago.to_i))
      mensagem = evento(message: { mid: 'm1', text: 'Oi' }).except(:referral)

      expect(described_class.marca_da_mensagem(inbox, mensagem.merge(timestamp: 1.hour.ago.to_i * 1000))).to eq({})
      expect(described_class.marca_da_mensagem(inbox, mensagem.merge(timestamp: 5.minutes.ago.to_i * 1000))).to eq(marca)
    end

    it 'a mensagem que não chegou a ser gravada não gasta o clique', :aggregate_failures do
      described_class.do_evento(evento)
      mensagem = evento(message: { mid: 'm1', text: 'Oi' }).except(:referral)
      Message.transaction(requires_new: true) do
        described_class.marca_da_mensagem(inbox, mensagem)
        raise ActiveRecord::Rollback
      end

      expect(described_class.marca_da_mensagem(inbox, mensagem)).to eq(marca)
    end

    it 'quem abriu o link e depois escreveu por um anúncio veio pelo anúncio' do
      described_class.do_evento(evento)
      mensagem = evento(message: { mid: 'm1', referral: { source: 'ADS', ad_id: '120200000000000001' } }).except(:referral)

      expect(described_class.marca_da_mensagem(inbox, mensagem)).to eq({})
    end

    it 'código de outra ferramenta, anúncio, outro Instagram ou flag desligada: nada', :aggregate_failures do
      [evento(ref: 'promo'), evento(ref: 'c2y-nao-existe'), evento(ref: nil), evento(para: 'outro-instagram'),
       evento(referral: { source: 'ADS', ad_id: '120200000000000001' })].each do |messaging|
        expect { described_class.do_evento(messaging) }.not_to have_enqueued_job(job)
      end

      account.disable_features!('instagram_portas_de_entrada')
      expect { described_class.do_evento(evento) }.not_to have_enqueued_job(job)
    end
  end

  describe '.abriu!' do
    it 'com o anúncio tocado antes de o job rodar, não manda a boas-vindas do link' do
      clique = 5.minutes.ago
      described_class.do_evento(evento.merge(timestamp: clique.to_i))
      described_class.do_evento(evento(referral: { source: 'ADS', ad_id: '120200000000000001' }))

      expect { described_class.abriu!(porta, pessoa, hora: Time.zone.at(clique.to_i)) }.not_to change(boas_vindas, :count)
    end

    it 'com a conversa aberta, a boas-vindas sai já e a janela de resposta conta do clique', :aggregate_failures do
      clique = 2.hours.ago
      # O evento que a Meta repete, mais velho, não encurta a janela.
      [clique, 5.hours.ago].each { |hora| described_class.abriu!(porta, pessoa, hora: hora) }

      expect(boas_vindas.sole).to have_attributes(content: porta.mensagem, additional_attributes: include(marca))
      expect(conversation.reload.additional_attributes[Crm::MetaAds::ComentariosIa::JanelaDoToque::CHAVE]).to eq(clique.to_i)
    end

    it 'a tela aberta libera o campo mesmo quando a boas-vindas não sai', :aggregate_failures do
      porta.update!(ligada: false)
      expect { described_class.abriu!(porta, pessoa) }
        .to have_enqueued_job(ActionCableBroadcastJob).with(anything, 'conversation.updated', hash_including(id: conversation.display_id), any_args)
      expect(boas_vindas).to be_empty
    end

    it 'o clique que passou de um dia na fila já não vale' do
      expect { described_class.abriu!(porta, pessoa, hora: 25.hours.ago) }
        .not_to(change { [boas_vindas.count, conversation.reload.additional_attributes] })
    end

    it 'dois cliques gravados ao mesmo tempo: vale o mais recente' do
      lida_antes = Conversation.find(conversation.id)
      janela = Crm::MetaAds::ComentariosIa::JanelaDoToque
      janela.anotar!(conversation, hora: 1.hour.ago)
      expect { janela.anotar!(lida_antes, hora: 5.hours.ago) }.not_to(change { conversation.reload.additional_attributes })
    end

    it 'com um clique mais novo gravado no meio, a tela recebe a janela que ficou gravada' do
      lida_antes = Conversation.find(conversation.id)
      janela = Crm::MetaAds::ComentariosIa::JanelaDoToque
      mais_novo = 1.hour.ago
      janela.anotar!(conversation, hora: mais_novo)
      allow(described_class).to receive(:conversa_aberta).and_return(lida_antes)
      allow(described_class).to receive(:liberar_o_campo)

      described_class.abriu!(porta, pessoa, hora: 5.hours.ago)

      gravada = have_attributes(additional_attributes: include(janela::CHAVE => mais_novo.to_i))
      expect(described_class).to have_received(:liberar_o_campo).with(gravada)
    end

    it 'com a conversa encerrada, ou quem a caixa não conhece, espera a próxima mensagem', :aggregate_failures do
      conversation.update!(status: :resolved)
      described_class.abriu!(porta, pessoa)
      inbox.update!(lock_to_single_conversation: true)
      described_class.abriu!(porta, pessoa)
      described_class.abriu!(porta, 'pessoa-nova')

      expect(boas_vindas).to be_empty
    end
  end

  describe '.marca_da_mensagem' do
    it 'acha o código na mensagem e no toque numa pergunta', :aggregate_failures do
      [{ message: { mid: 'm1', referral: { ref: porta.codigo } } }, { postback: { mid: 'm2', referral: { ref: porta.codigo } } }].each do |campos|
        expect(described_class.marca_da_mensagem(inbox, evento(**campos).except(:referral))).to eq(marca)
      end
    end

    it 'sem código, com o de outra caixa ou com a flag desligada, a mensagem nasce sem marca', :aggregate_failures do
      outra = create(:instagram_porta, :link, account: account)
      sem_codigo = evento(message: { mid: 'm1', text: 'Oi' }).except(:referral)

      expect(described_class.marca_da_mensagem(inbox, sem_codigo)).to eq({})
      expect(described_class.marca_da_mensagem(inbox, evento(message: { referral: { ref: outra.codigo } }).except(:referral))).to eq({})
      account.disable_features!('instagram_portas_de_entrada')
      # No produto, a caixa vem do banco a cada mensagem: a conta lida antes de desligar não vale aqui.
      expect(described_class.marca_da_mensagem(inbox.reload, evento)).to eq({})
    end
  end
end
